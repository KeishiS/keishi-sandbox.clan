"""Render the provisioned dashboard with the synthetic VM records."""

import base64
import json
import shutil
import urllib.parse
from playwright.sync_api import sync_playwright


with sync_playwright() as p:
    browser = p.chromium.launch(
        executable_path=shutil.which("chromium"),
        args=["--no-sandbox", "--disable-dev-shm-usage"],
    )
    context = browser.new_context(
        viewport={"width": 2400, "height": 1500},
        extra_http_headers={
            "Authorization": "Basic " + base64.b64encode(
                b"admin:test-only-observability-admin-password"
            ).decode(),
        },
    )
    # The test is local; do not fetch fonts, avatars, or other external resources.
    context.route("**/*", lambda route: route.continue_()
                  if route.request.url.startswith("http://127.0.0.1:3000/") else route.abort())
    page = context.new_page()
    page.set_default_timeout(60000)
    url = "http://127.0.0.1:3000/d/agent-activity/agent-activity"
    page.goto(url + "?var-host=%5Etest-host%24", wait_until="domcontentloaded")
    for category in ["ユーザ入力", "モデル応答要求", "モデル応答", "ツール実行結果", "実行の承認", "ツール群実行結果"]:
        page.get_by_text(category, exact=True).first.wait_for()
    assert page.get_by_text("補足: 使用量", exact=True).count() == 0
    assert page.get_by_text("補足: その他", exact=True).count() == 0
    page.screenshot(path="/tmp/agent-activity.png", full_page=True)
    scope_control = page.get_by_text("主要だけ表示", exact=True).locator("xpath=ancestor::*[.//*[@role='combobox']][1]")
    scope_control.get_by_role("combobox").click()
    page.get_by_text("すべて表示", exact=True).click()
    for category in ["補足: 使用量", "補足: 内部診断", "補足: その他"]:
        page.get_by_text(category, exact=True).first.wait_for()
    page.screenshot(path="/tmp/agent-activity.png", full_page=True)
    # Inspect computed cell backgrounds, rather than merely checking JSON color definitions.
    for category, rgb in [("ユーザ入力", "37, 99, 235"), ("モデル応答", "22, 163, 74"),
                          ("ツール実行結果", "124, 58, 237"), ("実行の承認", "71, 85, 105"),
                          ("ツール群実行結果", "120, 113, 108"), ("補足: その他", "100, 116, 139")]:
        colors = page.get_by_text(category, exact=True).first.evaluate("""element => {
            const colors = [];
            for (let e = element; e && e !== document.body; e = e.parentElement) {
                const style = getComputedStyle(e);
                colors.push(style.backgroundColor, style.backgroundImage);
            }
            return colors;
        }""")
        assert any(f"rgb({rgb})" in c or f"rgba({rgb}," in c for c in colors), colors

    # Click a real log row and inspect a field that the former table did not fetch.
    log_line = page.locator("[data-log-index]").filter(has_text="extra-attribute-preserved").first
    log_line.click()
    page.get_by_text("detail_marker", exact=True).first.wait_for()
    page.get_by_text("extra-attribute-preserved", exact=True).first.wait_for()
    page.get_by_text("output_truncated", exact=True).first.wait_for()
    page.get_by_text("conversation.id", exact=True).first.wait_for()
    page.screenshot(path="/tmp/agent-activity.png", full_page=True)
    scope_control = page.get_by_text("すべて表示", exact=True).locator("xpath=ancestor::*[.//*[@role='combobox']][1]")
    scope_control.get_by_role("combobox").click()
    page.get_by_text("主要だけ表示", exact=True).click()
    page.get_by_text("補足: 使用量", exact=True).wait_for(state="hidden")
    # The raw panel obeys the same switch, including logs outside tool results/responses.
    page.locator("[data-log-index]").filter(has_text="codex.sse_event").wait_for(state="hidden")

    # Exercise Grafana's variable interpolation, including a regex with anchors.
    page.goto(url + "?var-agent=claude-code&var-host=%5Etest-host%24&var-session=%5Eclaude-session%24",
              wait_until="domcontentloaded")
    page.get_by_text("printf claude", exact=True).first.wait_for()
    assert page.get_by_text("printf fixture", exact=True).count() == 0
    page.goto(url + "?var-host=%5Enonexistent%24", wait_until="domcontentloaded")
    page.get_by_text("No data", exact=True).first.wait_for()
    assert page.get_by_text("printf fixture", exact=True).count() == 0
    page.goto(url + "?var-host=%5Etoken-host%24&from=now-2d&to=now", wait_until="domcontentloaded")
    for title in ["日別入力トークン（日本時間）", "日別出力トークン（日本時間）"]:
        heading = page.get_by_text(title, exact=True)
        heading.scroll_into_view_if_needed()
        chart = heading.locator("xpath=ancestor::*[.//canvas][1]")
        chart.locator("canvas").first.wait_for()
        for agent in ["codex", "claude-code", "gemini", "local-llm"]:
            chart.get_by_text(agent, exact=True).first.wait_for()
    page.get_by_text("日別入力トークン（日本時間）", exact=True).evaluate("el => el.scrollIntoView({block: 'start'})")
    page.screenshot(path="/tmp/daily-tokens.png", full_page=True)

    page.goto(url + "?var-host=%5Elink-host%24&from=now-2d&to=now", wait_until="domcontentloaded")
    target_row = page.get_by_role("row").filter(has_text="unique-link-fixture").first
    link = target_row.get_by_role("link", name="詳細", exact=True)
    link.wait_for()
    href = link.get_attribute("href")
    assert href and "${" not in href, href
    panes = json.loads(urllib.parse.parse_qs(urllib.parse.urlparse(href).query)["panes"][0])
    assert panes["detail"]["datasource"] == "victorialogs"
    with page.expect_popup() as popup_info:
        link.click()
    explore = popup_info.value
    explore.wait_for_load_state("domcontentloaded")
    explore.get_by_text("unique-link-fixture", exact=False).first.wait_for()
    assert explore.get_by_text("duplicate-link-fixture", exact=False).count() == 0
    explore.screenshot(path="/tmp/explore-detail.png", full_page=True)
    explore.close()
    browser.close()

print("PASS: dashboard rendering, colored categories, log row details, agent/host/session filters")

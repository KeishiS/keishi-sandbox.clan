"""Render the provisioned dashboard with the synthetic VM records."""

import base64
import shutil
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
    for category in ["ユーザー入力", "エージェント応答", "ツール実行・承認", "使用量・性能", "API通信", "内部診断", "その他"]:
        page.get_by_text(category, exact=True).first.wait_for()
    page.screenshot(path="/tmp/agent-activity.png", full_page=True)
    # Inspect computed cell backgrounds, rather than merely checking JSON color definitions.
    for category, rgb in [("ユーザー入力", "37, 99, 235"), ("エージェント応答", "22, 163, 74"),
                          ("ツール実行・承認", "124, 58, 237"), ("その他", "100, 116, 139")]:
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

    # Exercise Grafana's variable interpolation, including a regex with anchors.
    page.goto(url + "?var-agent=claude-code&var-host=%5Etest-host%24&var-session=%5Eclaude-session%24",
              wait_until="domcontentloaded")
    page.get_by_text("printf claude", exact=True).first.wait_for()
    assert page.get_by_text("printf fixture", exact=True).count() == 0
    page.goto(url + "?var-host=%5Enonexistent%24", wait_until="domcontentloaded")
    page.get_by_text("No data", exact=True).first.wait_for()
    assert page.get_by_text("printf fixture", exact=True).count() == 0
    page.goto(url + "?var-host=%5Etoken-host%24&from=now-2d&to=now", wait_until="domcontentloaded")
    page.get_by_text("日別トークン使用量（日本時間）", exact=True).scroll_into_view_if_needed()
    for label in ["入力トークン", "出力トークン", "gemini", "local-llm", "301", "452"]:
        page.get_by_text(label, exact=True).first.wait_for()
    page.screenshot(path="/tmp/daily-tokens.png", full_page=True)
    browser.close()

print("PASS: dashboard rendering, colored categories, log row details, agent/host/session filters")

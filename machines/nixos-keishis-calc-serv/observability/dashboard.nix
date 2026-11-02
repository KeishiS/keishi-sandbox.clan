let
  datasource = {
    type = "victoriametrics-logs-datasource";
    uid = "victorialogs";
  };

  column = field: label: { inherit field label; };
  mark = text: color: { inherit text color; };

  # columnsの順に表示する、Grafanaの表パネルを作る。
  table =
    {
      id,
      title,
      y,
      h,
      query,
      columns,
      overrides ? [ ],
    }:
    let
      indexed =
        f:
        builtins.listToAttrs (
          builtins.genList (
            i:
            let
              item = builtins.elemAt columns i;
            in
            {
              name = item.field;
              value = f i item;
            }
          ) (builtins.length columns)
        );
    in
    {
      inherit id title datasource;
      type = "table";
      gridPos = {
        x = 0;
        w = 24;
        inherit y h;
      };
      targets = [
        {
          refId = "A";
          inherit datasource;
          expr = query;
          queryType = "instant";
          maxLines = 200;
        }
      ];
      transformations = [
        {
          id = "extractFields";
          options = {
            source = "labels";
            format = "json";
            replace = true;
            keepTime = true;
          };
        }
        {
          id = "organize";
          options = {
            indexByName = indexed (i: _: i);
            renameByName = indexed (_: item: item.label);
          };
        }
      ];
      fieldConfig = {
        # 長い値は1行に収め、セルの詳細表示で全文を読む。
        defaults.custom.inspect = true;
        inherit overrides;
      };
    };

  regex = pattern: text: color: {
    type = "regex";
    options = {
      inherit pattern;
      result = mark text color;
    };
  };

  # 値に応じてセルを色分けする。対応表にない空欄は無色にする。
  colored = label: mappings: {
    matcher = {
      id = "byName";
      options = label;
    };
    properties = [
      {
        id = "mappings";
        value = mappings;
      }
      {
        id = "color";
        value = {
          mode = "fixed";
          fixedColor = "transparent";
        };
      }
      {
        id = "custom.cellOptions";
        value.type = "color-background";
      }
    ];
  };

  # Codexは codex.tool_result、Claude Codeは tool_result の形式。
  categories = [
    (regex "^(codex\\.)?user_prompt$" "ユーザー入力" "#2563EB")
    (regex "^(codex\\.)?(agent_response|assistant_response)$" "エージェント応答" "#16A34A")
    (regex "^(codex\\.)?(tool_decision|tool_result)$" "ツール実行・承認" "#7C3AED")
    (regex "^usage$" "使用量・性能" "#D97706")
    (regex "^(codex\\.)?(api_request|api_error|api_refusal|sse_event|websocket_[a-z_]+)$" "API通信"
      "#0891B2"
    )
    (regex ".*" "内部診断" "#6B7280")
  ];

  results = [
    {
      type = "value";
      options = {
        "true" = mark "呼出成功" "#15803D";
        "false" = mark "呼出失敗" "#DC2626";
        approved = mark "実行承認" "#475569";
        accept = mark "実行承認" "#475569";
        denied = mark "実行拒否" "#DC2626";
        reject = mark "実行拒否" "#DC2626";
      };
    }
  ];

  newest = fields: ''
    | sort by (_time) desc
    | limit 200
    | fields ${fields}'';

  # OTLPの属性名を保持する。OpenObserve側で変換されたアンダースコア名は使わない。
  logFilter = ''
    agent:~"$agent" host:~''${host:doublequote}
    (conversation.id:~''${session:doublequote} or session.id:~''${session:doublequote})
  '';
  baseQuery = ''
    ${logFilter}
    | format "<conversation.id><session.id>" as session
    | format "<call_id><tool_use_id>" as invocation
    | format "<tool_name>" as tool
    | format if (tool_namespace:*) "<tool_namespace>.<tool_name>" as tool
    | format "false" as is_wrapper
    | format if (tool_namespace:="functions" tool_name:="exec") "true" as is_wrapper
  '';

  textFilter = name: label: {
    inherit name label;
    type = "textbox";
    query = ".*";
    current = {
      text = ".*";
      value = ".*";
    };
  };
in
{
  uid = "agent-activity";
  title = "Agent activity";
  schemaVersion = 41;
  editable = false;
  time = {
    from = "now-24h";
    to = "now";
  };
  templating.list = [
    {
      name = "agent";
      label = "エージェント";
      type = "custom";
      query = "codex,claude-code";
      includeAll = true;
      allValue = ".*";
      current = {
        text = "All";
        value = "$__all";
      };
    }
    (textFilter "host" "端末（正規表現）")
    (textFilter "session" "会話ID（正規表現）")
  ];
  panels = [
    (table {
      id = 1;
      title = "実行履歴";
      y = 0;
      h = 18;
      # 本文はCodexの診断ログだけ要約に使う。Claude Codeの本文はイベント名である。
      query = ''
        ${baseQuery}
        | format "<event.name>" as category
        | format if (category:="") "internal" as category
        | format if (event.name:="codex.turn_ttft" or event_kind:="response.completed") "usage" as category
        | format "<success>" as result
        | format if (decision:*) "<decision>" as result
        | unpack_json if (arguments:*) from arguments fields (cmd)
        | unpack_json if (tool_parameters:*) from tool_parameters fields (full_command)
        | format "<cmd><full_command>" as command
        | format "<response>" as summary
        | format if (summary:="") "<output>" as summary
        | format if (summary:="") "<prompt>" as summary
        | format if (summary:="") "<error>" as summary
        | format if (summary:="" agent:="codex") "<_msg>" as summary
        ${newest "_time, agent, host, category, event.name, tool, result, duration_ms, summary, command, session, invocation, is_wrapper, output_truncated, response_truncated"}
      '';
      columns = [
        (column "Time" "時刻")
        (column "agent" "エージェント")
        (column "host" "端末")
        (column "category" "分類")
        (column "event.name" "イベント")
        (column "tool" "ツール")
        (column "result" "呼出成否・承認")
        (column "duration_ms" "所要時間（ms）")
        (column "summary" "要約")
        (column "command" "シェルコマンド")
        (column "session" "セッション")
        (column "invocation" "呼出ID")
        (column "is_wrapper" "外側のexec")
        (column "output_truncated" "出力の省略")
        (column "response_truncated" "応答の省略")
      ];
      overrides = [
        (colored "分類" categories)
        (colored "呼出成否・承認" results)
      ];
    })
    {
      id = 2;
      title = "ツールと応答の原文";
      description = "ログ行をクリックして詳細を展開します。送信時に省略された内容は復元できません。";
      type = "logs";
      inherit datasource;
      gridPos = {
        x = 0;
        y = 18;
        w = 24;
        h = 14;
      };
      targets = [
        {
          refId = "A";
          inherit datasource;
          queryType = "instant";
          maxLines = 200;
          # 本文がないCodexのイベントも表示できるよう、元の全項目をJSONにまとめる。
          # _msgが元からある場合もJSON内に保持する。保存済みデータは変更しない。
          expr = ''
            ${logFilter}
            event.name:~"(tool_result|tool_decision|agent_response|assistant_response)$"
            | sort by (_time) desc
            | limit 200
            | pack_json as _msg
          '';
        }
      ];
      options = {
        enableLogDetails = true;
        detailsMode = "inline";
        showTime = true;
        showLabels = false;
        showCommonLabels = false;
        wrapLogMessage = false;
        prettifyLogMessage = false;
        sortOrder = "Descending";
        dedupStrategy = "none";
      };
    }
  ];
}

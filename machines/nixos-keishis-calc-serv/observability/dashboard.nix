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
      maxLines ? 200,
      numericFields ? [ ],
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
          inherit maxLines;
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
      ]
      ++ (
        if numericFields == [ ] then
          [ ]
        else
          [
            {
              id = "convertFieldType";
              options.conversions = map (targetField: {
                inherit targetField;
                destinationType = "number";
              }) numericFields;
            }
          ]
      )
      ++ [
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

  # 分類はクエリで確定し、ここでは表示名と色だけを対応付ける。
  categories = [
    {
      type = "value";
      options = {
        input = mark "ユーザー入力" "#2563EB";
        response = mark "エージェント応答" "#16A34A";
        tool = mark "ツール実行・承認" "#7C3AED";
        api = mark "API通信" "#0891B2";
        usage = mark "使用量・性能" "#D97706";
        internal = mark "内部診断" "#6B7280";
        other = mark "その他" "#64748B";
      };
    }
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
    | format "<tool_name>" as tool
    | format if (tool_namespace:*) "<tool_namespace>.<tool_name>" as tool
    | format "false" as is_wrapper
    | format if (tool_namespace:="functions" tool_name:="exec") "true" as is_wrapper
  '';

  # 完了イベントだけを数える。入力のキャッシュ分はClaude Codeだけ別項目になっている。
  tokenQuery = ''
    ${logFilter}
    ((agent:in("codex", "local-llm") event.name:="codex.sse_event" event.kind:="response.completed")
      or (agent:="claude-code" event.name:="api_request")
      or (agent:="gemini" event.name:="gemini_cli.api_response"))
    | format "<input_token_count>" as normalized_input
    | format "<output_token_count>" as normalized_output
    | format "0" as normalized_cache_read
    | format "0" as normalized_cache_write
    | format if (agent:="claude-code") "<input_tokens>" as normalized_input
    | format if (agent:="claude-code") "<output_tokens>" as normalized_output
    | format if (agent:="claude-code" cache_read_tokens:*) "<cache_read_tokens>" as normalized_cache_read
    | format if (agent:="claude-code" cache_creation_tokens:*) "<cache_creation_tokens>" as normalized_cache_write
    | filter normalized_input:~"^[0-9]+$" normalized_output:~"^[0-9]+$" normalized_cache_read:~"^[0-9]+$" normalized_cache_write:~"^[0-9]+$"
    | math normalized_input + normalized_cache_read + normalized_cache_write as input_total, normalized_output + 0 as output_total
    | stats by (_time:1d offset 9h, agent) sum(input_total) as input_tokens, sum(output_total) as output_tokens
    | sort by (_time desc, agent)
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
  timezone = "Asia/Tokyo";
  time = {
    from = "now-24h";
    to = "now";
  };
  templating.list = [
    {
      name = "agent";
      label = "エージェント";
      type = "custom";
      query = "codex,claude-code,gemini,local-llm";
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
        | format "other" as category
        | format if (event.name:~"^(codex[.])?user_prompt$") "input" as category
        | format if (event.name:~"^(codex[.])?(agent_response|assistant_response)$") "response" as category
        | format if (event.name:~"^(codex[.])?(tool_decision|tool_result)$" or event.name:="codex.sandbox_outcome") "tool" as category
        | format if (event.name:~"^(codex[.])?(api_request|api_error|api_refusal|sse_event|websocket_connect|websocket_request|websocket_event)$") "api" as category
        | format if (event.name:="codex.turn_ttft" or (event.name:~"^(codex[.])?sse_event$" event.kind:="response.completed") or (agent:="gemini" event.name:="gemini_cli.api_response")) "usage" as category
        | format if (event.name:in("codex.startup_phase", "codex.conversation_starts")) "internal" as category
        | format if (agent:in("codex", "local-llm") event.name:="" ((scope.name:="codex_otel::events::session_telemetry" _msg:="runtime metrics reset skipped: runtime metrics snapshot reader is not enabled") or (scope.name:="codex_otel::auth_storage" _msg:="credential storage file fallback completed") or (scope.name:="codex_otel::metrics::client" _msg:="flushing OTEL metrics"))) "internal" as category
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
        ${newest "_time, agent, host, category, event.name, tool, result, duration_ms, summary, command, is_wrapper"}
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
        (column "is_wrapper" "外側のexec")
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
    (
      (table {
        id = 3;
        title = "日別トークン使用量（日本時間）";
        y = 32;
        h = 12;
        query = tokenQuery;
        maxLines = 1000;
        numericFields = [
          "input_tokens"
          "output_tokens"
        ];
        columns = [
          (column "Time" "日付")
          (column "agent" "エージェント")
          (column "input_tokens" "入力トークン")
          (column "output_tokens" "出力トークン")
        ];
        overrides = [
          {
            matcher = {
              id = "byName";
              options = "日付";
            };
            properties = [
              {
                id = "unit";
                value = "time:YYYY-MM-DD";
              }
            ];
          }
        ];
      })
      // {
        description = "選択期間内の完了イベントを日本時間の日付で集計します。入力はキャッシュを含み、出力は各CLIの報告値です。未受信の日・送信元は表示しません。";
      }
    )
  ];
}

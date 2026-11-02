{ lib }:
let
  datasource = {
    type = "victoriametrics-logs-datasource";
    uid = "victorialogs";
  };

  column = field: label: { inherit field label; };
  mark = text: color: { inherit text color; };

  # 固定順序・JSONエスケープで照合キーを作る。UI用の分類や項目順序には依存させない。
  fingerprint = ''
    | format '[<q:_stream_id>,<q:_time>,<q:event.name>,<q:event.kind>,<q:event_name>,<q:conversation.id>,<q:session.id>,<q:call_id>,<q:tool_use_id>,<q:item.id>,<q:request_id>,<q:tool_namespace>,<q:tool_name>,<q:arguments>,<q:tool_parameters>,<q:tool_input>,<q:output>,<q:response>,<q:response_text>,<q:prompt>,<q:decision>,<q:outcome>,<q:success>,<q:endpoint>,<q:error>,<q:error.message>,<q:input_token_count>,<q:output_token_count>,<q:input_tokens>,<q:output_tokens>,<q:cached_token_count>,<q:cache_read_tokens>,<q:cache_creation_tokens>,<q:duration_ms>,<q:startup.phase>,<q:scope.name>,<q:_msg>]' as __log_identity
    | hash(__log_identity) as __log_hash
    | format 'v1-<__log_hash>' as log_id
    | delete __log_identity, __log_hash
  '';
  exploreQuery = ''
    _stream_id:__LOG_STREAM__ _time:[__LOG_TIME__, __LOG_TIME__]
    ${fingerprint}
    | filter log_id:="__LOG_ID__"
    | sort by (_time)
    | fields *
    | limit 200
    | pack_json as _msg
  '';
  exploreUrl =
    "/explore?schemaVersion=1&orgId=\${__org.id}&panes="
    + (builtins.replaceStrings
      [ "__LOG_STREAM__" "__LOG_TIME__" "__LOG_ID__" "__RANGE_FROM__" "__RANGE_TO__" ]
      [
        "\${__data.fields.log_stream_id:percentencode}"
        "\${__data.fields.log_time:percentencode}"
        "\${__data.fields.log_id:percentencode}"
        "\${__from}"
        "\${__to}"
      ]
      (
        lib.escapeURL (
          builtins.toJSON {
            detail = {
              datasource = datasource.uid;
              queries = [
                {
                  refId = "A";
                  inherit datasource;
                  queryType = "instant";
                  editorMode = "code";
                  maxLines = 200;
                  expr = exploreQuery;
                }
              ];
              range = {
                from = "__RANGE_FROM__";
                to = "__RANGE_TO__";
              };
            };
          }
        )
      )
    );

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
            excludeByName.log_group = true;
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
        input = mark "ユーザ入力" "#2563EB";
        request = mark "モデル応答要求" "#0284C7";
        response = mark "モデル応答" "#16A34A";
        tool = mark "ツール実行結果" "#7C3AED";
        approval = mark "実行の承認" "#475569";
        rejection = mark "実行の拒否" "#DC2626";
        orchestration = mark "ツール群実行結果" "#78716C";
        api = mark "補足: API通信" "#0891B2";
        usage = mark "補足: 使用量" "#D97706";
        latency = mark "補足: 応答時間" "#A16207";
        internal = mark "補足: 内部診断" "#6B7280";
        other = mark "補足: その他" "#64748B";
      };
    }
  ];

  newest = fields: ''
    | sort by (_time) desc
    | fields *
    | limit 200
    ${fingerprint}
    | format "<_time>" as log_time
    | format "<_stream_id>" as log_stream_id
    | format "詳細" as detail_link
    | fields ${fields}'';

  # OTLPの属性名を保持する。OpenObserve側で変換されたアンダースコア名は使わない。
  logFilter = ''
    agent:~"$agent" host:~''${host:doublequote}
    (conversation.id:~''${session:doublequote} or session.id:~''${session:doublequote})
  '';

  # 主要を優先する。使用量の集計はこの表示用分類とは独立して行う。
  classify = ''
    | format "other" as category
    | format if (event.name:~"^(codex[.])?(api_request|api_error|api_refusal|sse_event|websocket_connect|websocket_event)$" or (agent:="gemini" event.name:in("gemini_cli.api_error", "gemini_cli.api_response"))) "api" as category
    | format if ((event.name:~"^(codex[.])?sse_event$" event.kind:="response.completed") or (agent:="gemini" event.name:="gemini_cli.api_response")) "usage" as category
    | format if (event.name:="codex.turn_ttft") "latency" as category
    | format if (event.name:in("codex.startup_phase", "codex.conversation_starts")) "internal" as category
    | format if (agent:in("codex", "local-llm") event.name:="" ((scope.name:="codex_otel::events::session_telemetry" _msg:="runtime metrics reset skipped: runtime metrics snapshot reader is not enabled") or (scope.name:="codex_otel::auth_storage" _msg:="credential storage file fallback completed") or (scope.name:="codex_otel::metrics::client" _msg:="flushing OTEL metrics"))) "internal" as category
    | format if (event.name:~"^(codex[.])?user_prompt$") "input" as category
    | format if (event.name:~"^(codex[.])?websocket_request$" or (agent:in("codex", "local-llm") event.name:="codex.api_request" endpoint:in("/responses", "/v1/responses")) or (agent:="claude-code" event.name:="api_request") or (agent:="gemini" event.name:="gemini_cli.api_request")) "request" as category
    | format if (event.name:~"^(codex[.])?(agent_response|assistant_response)$" or (agent:="gemini" event.name:="gemini_cli.api_response" response_text:*)) "response" as category
    | format if (event.name:~"^(codex[.])?tool_result$") "tool" as category
    | format if (event.name:~"^(codex[.])?tool_result$" tool_namespace:="functions" tool_name:="exec") "orchestration" as category
    | format if (event.name:~"^(codex[.])?tool_decision$" decision:in("approved", "approved_for_session", "approved_with_amendment", "approved_mcp_policy_amendment", "approved_with_network_policy_allow", "accept")) "approval" as category
    | format if ((event.name:~"^(codex[.])?tool_decision$" decision:in("denied", "denied_with_network_policy_deny", "reject")) or (event.name:="codex.sandbox_outcome" outcome:="denied")) "rejection" as category
    | format "appendix" as log_group
    | format if (category:in("input", "request", "response", "tool", "orchestration", "approval", "rejection")) "main" as log_group
    | filter log_group:~''${log_scope:doublequote}
  '';
  baseQuery = ''
    ${logFilter}
    ${classify}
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
    | sort by (_time, agent)
  '';

  tokenChart = id: title: tokenField: x: {
    inherit id title datasource;
    type = "timeseries";
    description = "日本時間の日別合計。選択期間の途中の日は期間内の分だけです。未受信の日は0に補完しません。";
    gridPos = {
      inherit x;
      y = 32;
      w = 12;
      h = 12;
    };
    targets = [
      {
        refId = "A";
        inherit datasource;
        queryType = "instant";
        maxLines = 1000;
        expr = tokenQuery;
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
        id = "filterFieldsByName";
        options.include.names = [
          "Time"
          "agent"
          tokenField
        ];
      }
      {
        id = "convertFieldType";
        options.conversions = [
          {
            targetField = tokenField;
            destinationType = "number";
          }
        ];
      }
      {
        id = "prepareTimeSeries";
        options.format = "multi";
      }
    ];
    fieldConfig = {
      defaults = {
        displayName = "\${__field.labels.agent}";
        unit = "short";
        decimals = 0;
        min = 0;
        custom = {
          drawStyle = "line";
          lineInterpolation = "linear";
          lineWidth = 2;
          showPoints = "always";
          pointSize = 6;
          fillOpacity = 0;
          spanNulls = false;
          # 日付が抜けている区間を線で補間しない（閾値は25時間）。
          insertNulls = 90000000;
          stacking.mode = "none";
        };
      };
      overrides =
        map
          (entry: {
            matcher = {
              id = "byName";
              options = entry.agent;
            };
            properties = [
              {
                id = "color";
                value = {
                  mode = "fixed";
                  fixedColor = entry.color;
                };
              }
            ];
          })
          [
            {
              agent = "codex";
              color = "#2563EB";
            }
            {
              agent = "claude-code";
              color = "#D97706";
            }
            {
              agent = "gemini";
              color = "#16A34A";
            }
            {
              agent = "local-llm";
              color = "#7C3AED";
            }
          ];
    };
    options = {
      tooltip = {
        mode = "multi";
        sort = "desc";
      };
      legend = {
        displayMode = "table";
        placement = "bottom";
        calcs = [ "lastNotNull" ];
      };
    };
  };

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
      name = "log_scope";
      label = "ログ表示";
      type = "custom";
      query = "主要だけ表示 : main,すべて表示 : .*";
      current = {
        text = "主要だけ表示";
        value = "main";
      };
    }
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
        | unpack_json if (arguments:*) from arguments fields (cmd)
        | unpack_json if (tool_parameters:*) from tool_parameters fields (full_command)
        | format "<cmd><full_command>" as command
        | format "<response>" as summary
        | format if (summary:="") "<response_text>" as summary
        | format if (summary:="") "<output>" as summary
        | format if (summary:="") "<prompt>" as summary
        | format if (summary:="") "<error>" as summary
        | format if (summary:="") "<error.message>" as summary
        | format if (summary:="" agent:="codex") "<_msg>" as summary
        ${newest "_time, agent, host, log_group, category, event.name, tool, duration_ms, summary, command, is_wrapper, detail_link, log_time, log_stream_id, log_id"}
      '';
      columns = [
        (column "Time" "時刻")
        (column "detail_link" "詳細")
        (column "agent" "エージェント")
        (column "host" "端末")
        (column "category" "分類")
        (column "event.name" "イベント")
        (column "tool" "ツール")
        (column "duration_ms" "所要時間（ms）")
        (column "summary" "要約")
        (column "command" "シェルコマンド")
        (column "is_wrapper" "外側のexec")
      ];
      overrides = [
        (colored "分類" categories)
        {
          matcher = {
            id = "byName";
            options = "詳細";
          };
          properties = [
            {
              id = "links";
              value = [
                {
                  title = "詳細";
                  url = exploreUrl;
                  targetBlank = true;
                }
              ];
            }
            {
              id = "custom.cellOptions";
              value.type = "data-links";
            }
            {
              id = "custom.inspect";
              value = false;
            }
            {
              id = "custom.width";
              value = 70;
            }
          ];
        }
        {
          matcher = {
            id = "byRegexp";
            options = "^(log_time|log_stream_id|log_id)$";
          };
          # データリンクが参照できるよう、変換で削除せず表示だけ隠す。
          properties = [
            {
              id = "custom.hideFrom.viz";
              value = true;
            }
          ];
        }
        {
          matcher = {
            id = "byName";
            options = "分類";
          };
          properties = [
            {
              id = "custom.width";
              value = 220;
            }
          ];
        }
      ];
    })
    {
      id = 2;
      title = "ログの原文";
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
            ${classify}
            | sort by (_time) desc
            | fields *
            | limit 200
            ${fingerprint}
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
    (tokenChart 3 "日別入力トークン（日本時間）" "input_tokens" 0)
    (tokenChart 4 "日別出力トークン（日本時間）" "output_tokens" 12)
  ];
}

{ lib, roles }:
let
  servers = lib.attrValues roles.server.machines;
  proxies = lib.attrValues roles.proxy.machines;
in
{
  server =
    if builtins.length servers == 1 then
      (builtins.head servers).settings
    else
      throw "Kanidmインスタンスにはserverを1台指定してください。";
  proxy =
    if builtins.length proxies == 1 then
      (builtins.head proxies).settings
    else
      throw "Kanidmインスタンスにはproxyを1台指定してください。";
}

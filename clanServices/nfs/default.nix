{
  _class = "clan.service";
  manifest.name = "nfs";
  manifest.description = "LAN内のNFSサーバーとクライアント";
  manifest.categories = [ "System" ];
  manifest.readme = ''
    serverは指定したディレクトリをLANへ公開し、clientは同じパスに自動マウントします。
    1つのインスタンスにserverを1台割り当て、address・allowedNetwork・directoriesを指定します。
    データ領域の作成、ユーザーのUID/GID、ディレクトリの所有者は各端末で管理します。
  '';

  imports = [
    ./server.nix
    ./client.nix
  ];
}

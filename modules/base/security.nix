{
  security = {
    polkit.enable = true;
    rtkit.enable = true;
    sudo-rs.enable = true;
  };

  # wheel のユーザが sudo 時にパスワード認証を要求
  security.sudo-rs.wheelNeedsPassword = true;
}

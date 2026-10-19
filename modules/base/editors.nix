{
  programs.vim = {
    enable = true;
    defaultEditor = true;
  };
  environment.sessionVariables.VISUAL = "vim";

  programs.nano.nanorc = ''
    set softwrap
    set tabsize 4
    set tabstospaces
    set linenumbers
  '';
}

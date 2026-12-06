# XDG: the default browser (Zen) plus the file associations. Nothing is INSTALLED here (rule 4).
# Why applications.menu is mandatory for the KDE apps: docs/notes/desktop/desktop-plumbing.md
{ config, ... }:

let
  home = config.home.homeDirectory;
  zen = "zen-beta.desktop";
  zed = "dev.zed.Zed.desktop"; # the code editor (installed in modules/home/apps/zed.nix)
  dolphin = "org.kde.dolphin.desktop"; # the file manager (installed in modules/home/apps/dolphin.nix)
in
{
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "x-scheme-handler/http" = zen;
      "x-scheme-handler/https" = zen;
      "x-scheme-handler/about" = zen; # about:blank and so on
      "x-scheme-handler/unknown" = zen; # the fallback for an unknown scheme
      "text/html" = zen;
      "application/xhtml+xml" = zen;

      # Folders to Dolphin, explicitly: an editor that claims folders would otherwise win `xdg-open <dir>`.
      "inode/directory" = dolphin;

      # Text/code to Zed: without this a double click fell into a document reader or into NOTHING.
      "text/plain" = zed; # it also covers .nix/.ini/.conf/.env
      "text/markdown" = zed;
      "text/x-log" = zed;
      "text/csv" = zed;
      "application/json" = zed;
      "application/yaml" = zed;
      "application/toml" = zed;
      "text/x-python" = zed;
      "text/javascript" = zed;
      "text/vnd.trolltech.linguist" = zed; # .ts: shared-mime-info matches Qt Linguist, not TypeScript
    };
  };

  # applications.menu: KF6 resolves handlers through ksycoca, and kbuildsycoca only finds the
  # .desktop files by walking THIS menu. Without it, a double click fails in silence.
  xdg.configFile."menus/applications.menu".text = ''
    <!DOCTYPE Menu PUBLIC "-//freedesktop//DTD Menu 1.0//EN" "http://www.freedesktop.org/standards/menu-spec/menu-1.0.dtd">
    <Menu>
      <Name>Applications</Name>
      <DefaultAppDirs/>
      <DefaultDirectoryDirs/>
      <DefaultMergeDirs/>
      <Include><All/></Include>
    </Menu>
  '';

  # The home's own folders: what impermanence will persist whole, instead of file by file.
  xdg.userDirs = {
    enable = true;
    createDirectories = true;
    desktop = "${home}/Desktop";
    documents = "${home}/Documents";
    download = "${home}/Downloads";
    music = "${home}/Music";
    pictures = "${home}/Pictures";
    videos = "${home}/Videos";
    templates = null; # never used, it only left an empty folder behind
    publicShare = null;
    extraConfig.PROJECTS = "${home}/Projects";
  };
  # The file existed before it was declared, written by xdg-user-dirs-update.
  xdg.configFile."user-dirs.dirs".force = true;

  # Terminal apps (git, gh, xdg-open) read $BROWSER, not mimeapps.
  home.sessionVariables.BROWSER = "zen-beta";
}

{
  config,
  lib,
  pkgs,
  thisFlakePath,
  ...
}:
{
  home.packages = [
    # The package lacks libdbus, which the file dialog library loads at run time, so accepting a
    # file transfer did nothing. Patches a copy of the binary to avoid compiling Halloy here.
    (pkgs.symlinkJoin {
      inherit (pkgs.halloy) name;
      paths = [ pkgs.halloy ];
      nativeBuildInputs = [ pkgs.patchelf ];
      postBuild = ''
        rm $out/bin/halloy
        install -m755 ${pkgs.halloy}/bin/halloy $out/bin/halloy
        patchelf --add-rpath ${lib.getLib pkgs.dbus}/lib $out/bin/halloy
      '';
    })
  ];

  xdg = {
    enable = true;
    configFile."halloy/config.toml".source =
      config.lib.file.mkOutOfStoreSymlink "${thisFlakePath}/dotfiles/halloy/config.toml";
  };
}

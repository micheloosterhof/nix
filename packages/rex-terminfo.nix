# ABOUTME: Compiles Rex's xterm-rex/rex terminfo entry with ncurses `tic` so
# ABOUTME: TERM=xterm-rex resolves on every host in the fleet.
{
  lib,
  ncurses,
  runCommand,
}:
runCommand "rex-terminfo"
  {
    nativeBuildInputs = [ ncurses ];
    meta = {
      description = "Terminfo entry for Rex (xterm-rex / rex)";
      platforms = lib.platforms.unix;
    };
  }
  ''
    mkdir -p "$out/share/terminfo"
    tic -x -o "$out/share/terminfo" ${./xterm-rex.terminfo}
  ''

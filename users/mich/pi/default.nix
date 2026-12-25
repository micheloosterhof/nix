# ABOUTME: Pi's home config: the shared rules linked as its AGENTS.md, and the
# ABOUTME: authored settings merged into its settings.json. Skills come via ~/.agents.
{ lib, pkgs, ... }:

{
  home.file.".pi/agent/AGENTS.md".source = ../agents/AGENTS.md;

  # Pi also writes ~/.pi/agent/settings.json itself (defaultModel,
  # lastChangelogVersion), so merge the authored fragment the same way.
  home.activation.piSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run env PATH=${lib.makeBinPath [ pkgs.jq ]}:$PATH bash ${../agents/merge-settings.sh} \
      ${./settings.json} "$HOME/.pi/agent/settings.json"
  '';
}

# ABOUTME: Agent config shared by every coding agent: the skills fanned out to
# ABOUTME: ~/.agents/skills. Rules, skills and merge-settings.sh live beside it.
{ inputs }:

{
  config,
  lib,
  pkgs,
  ...
}:

{
  # The one skills tree every agent reads: the repo's own skills plus
  # DuckDB's.
  options.my.agents.skills = lib.mkOption {
    type = lib.types.package;
    internal = true;
    readOnly = true;
    description = "Skills tree linked into each agent's skills directory.";
    default = pkgs.symlinkJoin {
      name = "agent-skills";
      paths = [
        ./skills
        "${inputs.duckdb-skills}/skills"
      ];
    };
  };

  # Skills stay a real directory (recursive) so ad-hoc skills can be
  # drafted in place before being promoted into the repo. ~/.agents/skills
  # is the agent-neutral location Pi and Antigravity read; claude/ links
  # the same tree into ~/.claude/skills.
  config.home.file.".agents/skills" = {
    source = config.my.agents.skills;
    recursive = true;
  };
}

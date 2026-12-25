# ABOUTME: Agent config shared by every coding agent: the skills fanned out to
# ABOUTME: ~/.agents/skills. Rules, skills and merge-settings.sh live beside it.
{ ... }:

{
  # Skills stay a real directory (recursive) so ad-hoc skills can be
  # drafted in place before being promoted into the repo. ~/.agents/skills
  # is the agent-neutral location Pi and Antigravity read; claude/ links
  # the same tree into ~/.claude/skills.
  home.file.".agents/skills" = {
    source = ./skills;
    recursive = true;
  };
}

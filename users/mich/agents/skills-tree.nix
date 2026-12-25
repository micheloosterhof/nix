# ABOUTME: Builds the one skills tree every coding agent reads: the repo's own
# ABOUTME: skills plus three of DuckDB's, from the duckdb-skills flake input.
{ pkgs, duckdb-skills }:

let
  # Each DuckDB skill is renamed duckdb-<name>, folder and SKILL.md name
  # alike, so generic names like query and read-file stay unambiguous.
  # --replace-fail stops the build if upstream changes a renamed line.
  duckdbSkill =
    name:
    pkgs.runCommand "duckdb-${name}-skill" { } ''
      mkdir -p $out
      cp -r ${duckdb-skills}/skills/${name} $out/duckdb-${name}
      chmod -R u+w $out
      substituteInPlace $out/duckdb-${name}/SKILL.md \
        --replace-fail "name: ${name}" "name: duckdb-${name}" \
        --replace-quiet "/duckdb-skills:read-file" "/duckdb-read-file"
    '';
in
pkgs.symlinkJoin {
  name = "agent-skills";
  paths = [
    ./skills
  ]
  ++ map duckdbSkill [
    "convert-file"
    "query"
    "read-file"
  ];
}

# ABOUTME: Git diff drivers per language, so hunk headers name the enclosing
# ABOUTME: function, heading or Nix binding. Used by home-manager.nix and checks.
{
  # Built-in drivers, except nix, which nixFuncname below defines.
  attributes = [
    "*.nix diff=nix"
    "*.py diff=python"
    "*.go diff=golang"
    "*.rs diff=rust"
    "*.sh diff=bash"
    "*.bash diff=bash"
    "*.md diff=markdown"
    "*.c diff=cpp"
    "*.h diff=cpp"
    "*.cpp diff=cpp"
    "*.hpp diff=cpp"
    "*.css diff=css"
    "*.html diff=html"
    "*.rb diff=ruby"
    "*.pl diff=perl"
    "*.php diff=php"
  ];

  # A Nix binding that opens an attrset, list or call: "name = {", "[" or
  # "(". Nix turns \t into a tab here; git's regex would read a backslash-t
  # inside [ ] as the letter t.
  nixFuncname = "^[ \t]*([[:alnum:]_.\"\${}-]+[ \t]*=.*[{[(])[ \t]*$";
}

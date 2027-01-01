# Desktop / workstation profile entrypoint — delegates to focused modules
# under profiles/desktop/ (#242), keeping `../../profiles/desktop.nix` stable
# for hosts/ and scripts/new-host.sh (same pattern as home.nix -> home/).
{
  imports = [ ./desktop ];
}

# ABOUTME: Trial of authenticated time: chrony with NTS in place of
# ABOUTME: systemd-timesyncd, which speaks only plain NTP.
{ ... }:
{
  # Enabling chrony turns systemd-timesyncd off (the nixpkgs module forces it).
  flake.modules.nixos.nts.services.chrony = {
    enable = true;
    # Every server below must prove its identity with a TLS certificate
    # before chrony accepts its time.
    enableNTS = true;
    # Four operators, so no single one can shift the clock: chrony follows
    # the majority.
    servers = [
      "time.cloudflare.com"
      "ptbtime1.ptb.de"
      "ntppool1.time.nl"
      "nts.netnod.se"
    ];
  };
}

# ABOUTME: Time sync. VMs: timesyncd with the NTP servers the network hands
# ABOUTME: out. Servers: chrony with authenticated time (NTS) from four operators.
{ ... }:
{
  flake.modules.nixos.vm =
    { config, ... }:
    {
      services.timesyncd = {
        # No static servers on top of network-provided ones (the nixpkgs
        # default pins the pool as primary, doubling sources on networks
        # whose DHCP offers NTP). DHCP-offered servers reach timesyncd
        # through networkd's UseNTP, which the VMs enable (vm.nix).
        servers = [ ];
        fallbackServers = config.networking.timeServers;
      };
    };

  # Enabling chrony turns systemd-timesyncd off (the nixpkgs module forces it).
  flake.modules.nixos.server.services.chrony = {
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
    # A certificate is only valid between two dates, and a machine that
    # boots with a wrong clock would reject every one of them and never
    # get the right time. Skip that date check until the clock has been
    # set once.
    extraConfig = "nocerttimecheck 1";
  };
}

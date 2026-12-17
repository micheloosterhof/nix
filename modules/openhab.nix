# ABOUTME: openHAB home automation, exposed as the flake.modules.nixos.openhab
# ABOUTME: aggregate for hosts to compose.
{ ... }:
{
  flake.modules.nixos.openhab = {
    # openHAB isn't packaged in nixpkgs, so run the official image via the
    # podman backend (enabled in podman.nix). Host networking lets it
    # auto-discover devices (UPnP/mDNS/KNX); its data lives under
    # /var/lib/openhab (restore the old install's conf/userdata there).
    # The image is pinned by digest, so a pull can only ever fetch the
    # release named here; the tag is there for the reader.
    virtualisation.oci-containers = {
      backend = "podman";
      containers.openhab = {
        image = "docker.io/openhab/openhab:5.2.5@sha256:78bb11484098841c7a58fe101507b423d007ca0d17623dd2eea8fa26816a0f81";
        autoStart = true;
        extraOptions = [
          "--net=host"
          "--tty"
          "--device=/dev/ttyACM0"
        ];
        volumes = [
          "/var/lib/openhab/conf:/openhab/conf"
          "/var/lib/openhab/userdata:/openhab/userdata"
          "/var/lib/openhab/addons:/openhab/addons"
          "/etc/localtime:/etc/localtime:ro"
        ];
        environment = {
          OPENHAB_HTTP_PORT = "8080";
          OPENHAB_HTTPS_PORT = "8443";
        };
      };
    };

    # Podman refuses to start when bind-mount sources don't exist yet.
    systemd.tmpfiles.rules = [
      "d /var/lib/openhab 0755 root root -"
      "d /var/lib/openhab/conf 0755 root root -"
      "d /var/lib/openhab/userdata 0755 root root -"
      "d /var/lib/openhab/addons 0755 root root -"
    ];

    # openHAB runs with host networking, so open its UI port on the host
    # (also reachable over tailscale, which this doesn't cover per-interface).
    networking.firewall.allowedTCPPorts = [ 8443 ];

    # The UI is used over HTTPS. Plain HTTP on 8080 stays up only because the
    # image's health check asks http://localhost:8080/, and openHAB binds both
    # ports to every address. Refuse 8080 from anywhere but loopback, ahead of
    # the rules that accept whole trusted interfaces.
    networking.firewall.extraCommands = ''
      ip46tables -I nixos-fw 1 ! -i lo -p tcp --dport 8080 -j nixos-fw-refuse
    '';
  };
}

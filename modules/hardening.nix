# ABOUTME: Kernel security hardening for the VM guests (sysctls, boot params, a
# ABOUTME: module blacklist). Adapted from bivsk/nix-iv, which credits NotAShelf/nyx.
#
# Contributes to the vm and server aggregates, so it lands on fusion/utm/apple-vm
# and helium/nitrogen but not on darwin. The upstream's module.sig_enforce /
# lockdown=confidentiality / lsm= / rootflags settings are deliberately omitted —
# see the notes below.
{ ... }:
let
  hardening =
    { config, lib, ... }:
    {
      boot.kernel.sysctl = {
        # The Magic SysRq key lets a console user run low-level kernel commands;
        # we don't need it and it's a security concern. There is no
        # sysrq_always_enabled boot parameter: the kernel reads its presence,
        # not its value, so even sysrq_always_enabled=0 forces SysRq on.
        "kernel.sysrq" = 0;

        # Hide kernel pointers even from processes with CAP_SYSLOG.
        "kernel.kptr_restrict" = 2;

        # eBPF hardening that keeps the JIT (so tailscale/podman/tor stay fast,
        # unlike disabling it): block the unprivileged bpf() syscall entirely —
        # everything we run uses BPF as root — and constant-blind JITed programs
        # against spray attacks.
        "kernel.unprivileged_bpf_disabled" = true;
        "net.core.bpf_jit_harden" = 2;

        # Keep kernel memory addresses out of dmesg.
        "kernel.dmesg_restrict" = 1;

        # Prevent unintended fifo / regular-file writes in world-writable dirs.
        "fs.protected_fifos" = 2;
        "fs.protected_regular" = 2;

        # Disable SUID binary core dumps.
        "fs.suid_dumpable" = 0;

        # Disallow perf profiling without CAP_SYS_ADMIN.
        "kernel.perf_event_paranoid" = 3;

        # io_uring is a large, frequently exploited kernel attack surface and
        # nothing on these hosts uses it. 2 disables it for every process,
        # root included.
        "kernel.io_uring_disabled" = 2;

        # Only CAP_SYS_MODULE may autoload TTY line disciplines, so an
        # unprivileged user can't pull in a rarely-used, vulnerable one.
        "dev.tty.ldisc_autoload" = 0;

        # Disable the TIOCSTI ioctl, which injects keystrokes into another
        # process's terminal input queue (a known privilege-escalation path).
        "dev.tty.legacy_tiocsti" = 0;

        # Network hardening. Ignore ICMP redirects (MITM route injection) and
        # don't send them (we're not a router); log packets with impossible
        # source addresses. Reverse-path filtering is deliberately left to the
        # firewall's checkReversePath — a strict kernel rp_filter here would
        # break tailscale/wireguard on asymmetric paths.
        "net.ipv4.conf.all.accept_redirects" = false;
        "net.ipv4.conf.default.accept_redirects" = false;
        "net.ipv6.conf.all.accept_redirects" = false;
        "net.ipv6.conf.default.accept_redirects" = false;
        "net.ipv4.conf.all.send_redirects" = false;
        "net.ipv4.conf.default.send_redirects" = false;
        "net.ipv4.conf.all.log_martians" = true;
        "net.ipv4.conf.default.log_martians" = true;

        # Ignore RST segments for sockets in TIME-WAIT (RFC 1337 "TIME-WAIT
        # assassination"), so a forged RST can't tear the state down early.
        "net.ipv4.tcp_rfc1337" = true;

        # Multipath TCP only pays off with several network paths; these hosts
        # have one. Go 1.24+ enables it on every listener by default, which
        # exposes the kernel's MPTCP option parsing to any remote peer for no
        # gain (CVE-2026-80586, CVE-2026-80588). Refuse it at the kernel.
        "net.mptcp.enabled" = false;
      };

      boot.kernelParams = [
        # Make stack-based attacks on the kernel harder.
        "randomize_kstack_offset=on"

        # Break really old binaries rather than keep the legacy vsyscall table.
        "vsyscall=none"

        # Reduce a heap attack's exposure to a single cache; don't merge slabs.
        "slab_nomerge"

        # Zero memory when it is freed, so freed pages and heap objects can't
        # leak old contents; zero-on-allocate is already the kernel default
        # (CONFIG_INIT_ON_ALLOC_DEFAULT_ON). Not page_poison=1: page
        # poisoning takes precedence over both and turns heap initialization
        # off ("mem auto-init: ... heap alloc:off, heap free:off" in dmesg).
        "init_on_free=1"

        # Shuffle the free lists — less predictable page allocation.
        "page_alloc.shuffle=1"

        # debugfs exposes kernel internals; nothing on these hosts uses it.
        "debugfs=off"

        # Don't let the kernel blank the framebuffer out from under plymouth.
        "fbcon=nodefer"

        # Deliberately NOT taken from the upstream list, because they break a
        # stock NixOS VM:
        #   module.sig_enforce=1 / lockdown=confidentiality
        #     — both require signed kernel modules; NixOS doesn't sign them, so
        #       virtio/vmwgfx/uinput/overlay would fail to load. Needs a
        #       module-signing setup before it can be enabled.
        #   lsm=landlock,lockdown,yama,integrity,apparmor,bpf,tomoyo,selinux
        #     — forces LSMs with no matching NixOS policy; left to NixOS defaults.
        #   rootflags=noatime
        #     — redundant; set it per-filesystem if wanted.
      ];

      # Block replacing the running kernel: sets kernel.kexec_load_disabled
      # (both kexec syscalls) and disables hibernation. Consequence: nixos-anywhere
      # can't kexec a running NixOS host into its installer; reprovision from an
      # ISO or the provider's rescue system instead.
      security.protectKernelImage = true;

      # sshd is key-only already (ssh.nix); also forbid keyboard-interactive auth
      # and restrict login to the one real user.
      services.openssh.settings = {
        KbdInteractiveAuthentication = false;
        AllowUsers = [ "mich" ];

        # Probe the client after 10 idle minutes and drop the session if the
        # probe goes unanswered (STIG V-268142/143). A live idle client
        # answers and stays connected.
        ClientAliveInterval = 600;
        ClientAliveCountMax = 1;

        # One unauthenticated connection at a time per source address (/32
        # IPv4, /128 IPv6), against the DHEat key-exchange DoS
        # (CVE-2002-20001). Authenticated sessions don't count toward it.
        PerSourceMaxStartups = 1;
        PerSourceNetBlockSize = "32:128";
      };

      # Only wheel-group users may sudo, even if a sudoers entry says otherwise.
      security.sudo.execWheelOnly = true;

      # Don't let the boot menu edit the kernel command line — that's a path to a
      # root shell from console access. Selecting boot entries (incl. the sway
      # specialisation) still works.
      boot.loader.systemd-boot.editor = lib.mkIf config.boot.loader.systemd-boot.enable false;

      # Unload attack surface we never use on these VMs.
      boot.blacklistedKernelModules = [
        # Obscure network protocols.
        "ieee802154" # IEEE 802.15.4
        "ieee802154_socket" # IEEE 802.15.4 socket family
        "appletalk" # Appletalk
        "atm" # ATM
        "ax25" # Amateur X.25
        "can" # Controller Area Network
        "dccp" # Datagram Congestion Control Protocol
        "decnet" # DECnet
        "econet" # Econet
        "ipx" # Internetwork Packet Exchange
        "n-hdlc" # High-level Data Link Control
        "netrom" # NetRom
        "p8022" # IEEE 802.3
        "p8023" # Novell raw IEEE 802.3
        "psnap" # Subnetwork Access Protocol
        "rds" # Reliable Datagram Sockets
        "rose" # ROSE
        "sctp" # Stream Control Transmission Protocol
        "tipc" # Transparent Inter-Process Communication
        "x25" # X.25

        # Rare or insufficiently audited filesystems. overlay (podman) and the
        # fuse-based vmhgfs (/host) are intentionally NOT here.
        "adfs"
        "affs"
        "befs"
        "bfs"
        "cifs"
        "cramfs"
        "efs"
        "erofs"
        "exofs"
        "f2fs"
        "freevxfs"
        "gfs2"
        "hfs"
        "hfsplus"
        "hpfs"
        "jffs2"
        "jfs"
        "ksmbd"
        "minix"
        "nfs"
        "nfsv3"
        "nfsv4"
        "nilfs2"
        "omfs"
        "qnx4"
        "qnx6"
        "squashfs" # NOTE: also blocks mounting AppImages (they're squashfs).
        "sysv"
        "udf"
        "vivid" # Virtual Video Test Driver

        # Block DMA-attack transports (absent in these VMs anyway).
        "firewire-core"
        "thunderbolt"
      ];
    };
in
{
  flake.modules.nixos.vm = hardening;
  flake.modules.nixos.server = {
    imports = [ hardening ];

    # ptrace only with CAP_SYS_PTRACE: an unprivileged process can't attach to
    # or trace even its own children. The VMs keep the kernel default (1,
    # parent-to-child only) so gdb, strace and delve still work as mich.
    boot.kernel.sysctl."kernel.yama.ptrace_scope" = 2;

    # A crashed daemon's core holds its memory, keys included. Nobody debugs
    # from cores on the servers, so don't write them to disk at all.
    systemd.coredump.settings.Coredump.Storage = "none";
  };
}

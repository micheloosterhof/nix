# Connectivity info for a remote host (VM, bare metal, or cloud).
# NIXADDR defaults to NIXNAME when NIXNAME is passed explicitly (for
# ~/.ssh/config aliases like nitrogen and helium). NIXPORT is optional; when
# unset, ssh uses the port from ~/.ssh/config (or 22).
NIXADDR ?= unset
NIXPORT ?=
NIXUSER ?= mich

# Get the path to this Makefile and directory
MAKEFILE_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

# We need to do some OS switching below.
UNAME := $(shell uname)

# NIXNAME identifies the remote host's nixosConfiguration, used by the
# remote/* targets (any ssh-reachable host: the VMs, helium, nitrogen).
NIXNAME ?= vm-aarch64-fusion

# Resolve the target address: explicit NIXADDR wins, otherwise fall back to
# an explicitly passed NIXNAME so `make remote/deploy NIXNAME=nitrogen` works
# without repeating NIXADDR.
ifneq ($(NIXADDR),unset)
  REMOTE_ADDR := $(NIXADDR)
else ifneq ($(origin NIXNAME),file)
  REMOTE_ADDR := $(NIXNAME)
else
  REMOTE_ADDR := unset
endif

# LOCAL_NAME identifies the config for the LOCAL host's switch/test targets.
# On Darwin we always rebuild neon regardless of what NIXNAME is set to for
# the remote host workflow.
ifeq ($(UNAME), Darwin)
  LOCAL_NAME := neon
else
  LOCAL_NAME := $(NIXNAME)
endif

# SSH command for established remote hosts: respects ~/.ssh/config (host
# aliases, ports, ControlMaster) and ~/.ssh/known_hosts (real host-key checks).
SSH_PORT_OPT := $(if $(NIXPORT),-p$(NIXPORT),)
SSH_CMD := ssh -o PubkeyAuthentication=yes $(SSH_PORT_OPT)
PROVISION_PORT := $(or $(NIXPORT),22)

.PHONY: help
help: ## Show this help
	@grep -E '^[a-zA-Z0-9_/-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'

.PHONY: fmt
fmt: .treefmt.stamp ## Format the repo with treefmt (nixfmt, deadnix, shellcheck, shfmt, actionlint)
	@./.treefmt/bin/treefmt

.PHONY: fmt/check
fmt/check: .treefmt.stamp ## Check formatting without writing changes
	@./.treefmt/bin/treefmt --fail-on-change

# Gc-rooted treefmt wrapper: `nix fmt` re-evaluates the flake on every run
# (minutes when the eval cache is cold), while the built wrapper starts
# instantly and only needs rebuilding when the formatter config or the
# pinned inputs change.
.treefmt.stamp: modules/checks.nix flake.lock
	nix build ".#formatter.$$(nix config show system)" --out-link .treefmt
	@touch $@

.PHONY: lint
lint: ## Evaluate flake checks without building (CI builds them via check.yml)
	nix flake check --no-build

.PHONY: hooks
hooks: ## Install the git pre-commit hooks
	pre-commit install

# A path flake only copies git-tracked files, so a new module is invisible
# to the build until it is at least intent-to-add staged. --intent-to-add
# honours .gitignore, which already covers result, backup.tar.gz* and
# iso/nixos.iso. Not a prerequisite of the remote/* targets: remote/copy
# rsyncs the worktree and does not care what git tracks.
.PHONY: stage
stage:
	@git add --intent-to-add .

.PHONY: switch
switch: stage ## Build + activate the current host (Darwin or NixOS)
ifeq ($(UNAME), Darwin)
	sudo darwin-rebuild switch --flake "$$(pwd)#${LOCAL_NAME}"
else
	sudo nixos-rebuild switch --flake ".#${LOCAL_NAME}"
endif

.PHONY: test
test: stage ## Build + activate without persisting (no boot entry)
ifeq ($(UNAME), Darwin)
	sudo darwin-rebuild test --flake "$$(pwd)#${LOCAL_NAME}"
else
	sudo nixos-rebuild test --flake ".#${LOCAL_NAME}"
endif

.PHONY: build
build: stage ## Build the configuration only (no activation)
ifeq ($(UNAME), Darwin)
	darwin-rebuild build --flake "$$(pwd)#${LOCAL_NAME}"
else
	nixos-rebuild build --flake ".#${LOCAL_NAME}"
endif

.PHONY: check
check: stage ## Build + run activation checks without switching
ifeq ($(UNAME), Darwin)
	sudo darwin-rebuild check --flake "$$(pwd)#${LOCAL_NAME}"
else
	sudo nixos-rebuild dry-activate --flake ".#${LOCAL_NAME}"
endif

# Path to the active system profile (same on NixOS and nix-darwin).
SYSTEM_PROFILE := /nix/var/nix/profiles/system

.PHONY: upp
upp: ## Bump a single flake input: make upp INPUT=home-manager
	@test -n "$(INPUT)" || { echo "Usage: make upp INPUT=<flake-input>"; exit 1; }
	nix flake update $(INPUT)

.PHONY: history
history: ## List system generations with dates
	nix profile history --profile $(SYSTEM_PROFILE)

.PHONY: rollback
rollback: ## Roll back to the previous system generation
ifeq ($(UNAME), Darwin)
	sudo darwin-rebuild --rollback
else
	sudo nixos-rebuild switch --rollback
endif

.PHONY: repl
repl: ## Open a nix repl with this flake's outputs in scope
	nix repl .

# 30d matches the declarative weekly GC policy (nix-settings.nix).
.PHONY: gc
gc: ## Delete system generations older than 30d and collect store garbage
	sudo nix profile wipe-history --profile $(SYSTEM_PROFILE) --older-than 30d
	nix store gc

# The customized linux-builder image is an aarch64-linux derivation that
# cache.nixos.org does not carry, and a fresh Mac cannot build it before it
# has a working builder. Seeding the cache from a Mac that already has one
# is what makes that first bootstrap possible.
.PHONY: cachix/seed
cachix/seed: ## Push the linux-builder image closure to the cachix cache
	nix build --no-link ".#darwinConfigurations.neon.config.nix.linux-builder.package"
	nix run nixpkgs#cachix -- push micheloosterhof \
		"$$(nix eval --raw '.#darwinConfigurations.neon.config.nix.linux-builder.package.outPath')"

.PHONY: store/verify
store/verify: ## Check the integrity of every store path
	nix store verify --all

.PHONY: store/repair
store/repair: ## Verify with content hashing and repair broken store paths
	sudo nix-store --verify --check-contents --repair

# Backup secrets so that we can transfer them to new machines via
# sneakernet or other means. The archive carries private ssh and gnupg keys,
# so it only ever exists encrypted under a passphrase (age -p): the plaintext
# stays in the pipe. pipefail so a tar failure isn't hidden by age's success,
# umask so the archive is unreadable to anyone else.
.PHONY: secrets/backup
secrets/backup: ## Tar ~/.ssh and ~/.gnupg into passphrase-encrypted backup.tar.gz.age
	set -o pipefail; umask 077; tar -czvf - \
		-C $(HOME) \
		--exclude='.gnupg/.#*' \
		--exclude='.gnupg/S.*' \
		--exclude='.gnupg/*.conf' \
		--exclude='.ssh/environment' \
		.ssh/ \
		.gnupg \
		| age --passphrase --output $(MAKEFILE_DIR)/backup.tar.gz.age

.PHONY: secrets/restore
secrets/restore: ## Decrypt backup.tar.gz.age back into ~
	if [ ! -f $(MAKEFILE_DIR)/backup.tar.gz.age ]; then \
		echo "Error: backup.tar.gz.age not found in $(MAKEFILE_DIR)"; \
		exit 1; \
	fi
	echo "Restoring SSH keys and GPG keyring from backup..."
	mkdir -p $(HOME)/.ssh $(HOME)/.gnupg
	set -o pipefail; umask 077; age --decrypt $(MAKEFILE_DIR)/backup.tar.gz.age \
		| tar -xzvf - -C $(HOME)
	chmod 700 $(HOME)/.ssh $(HOME)/.gnupg
	chmod 600 $(HOME)/.ssh/* || true
	chmod 700 $(HOME)/.gnupg/* || true

# Every remote/* target refuses to run against the unset placeholder;
# a stale or forgotten target must fail here, not on the wrong machine.
.PHONY: remote/check-addr
remote/check-addr:
	@test "$(REMOTE_ADDR)" != "unset" || { \
		echo "error: NIXADDR/NIXNAME is not set; pass NIXNAME=<host> (or NIXADDR=<host>)"; exit 1; }

# Targets that build and activate a config refuse the NIXNAME default, so
# a forgotten NIXNAME can't build (or switch to) vm-aarch64-fusion on
# another host.
.PHONY: remote/check-name
remote/check-name:
	@test "$(origin NIXNAME)" != "file" || { \
		echo "error: NIXNAME is not set; pass NIXNAME=<host>"; exit 1; }

# Provision a fresh NixOS install onto any ssh-reachable Linux (an ISO-booted
# VM, or a running distro that nixos-anywhere kexecs into the installer).
# Partitions per the disko spec in the host file, installs the flake config and
# reboots. Set NIXADDR + NIXNAME (+ NIXPORT). Afterwards run remote/secrets.
# NOTE: nixos-anywhere kexec needs enough RAM; a tiny host (~1 GB) needs
# nixos-infect instead.
.PHONY: remote/provision
remote/provision: remote/check-addr ## Install NixOS onto a remote host via nixos-anywhere + disko
	@test "$(origin NIXNAME)" = "command line" || { \
		echo "error: remote/provision ERASES the target's disks;"; \
		echo "       pass NIXNAME=<host> explicitly (the default is not accepted here)"; exit 1; }
	@echo "Provisioning root@$(REMOTE_ADDR) as $(NIXNAME): disks will be repartitioned per its disko spec."
	nix run github:nix-community/nixos-anywhere -- \
		--flake ".#$(NIXNAME)" \
		--ssh-port $(PROVISION_PORT) \
		root@$(REMOTE_ADDR)

# copy our secrets into the remote host
.PHONY: remote/secrets
remote/secrets: remote/check-addr ## rsync ~/.gnupg and ~/.ssh to the remote host
	# GPG keyring
	rsync -av -e '$(SSH_CMD)' \
		--exclude='.#*' \
		--exclude='S.*' \
		--exclude='*.conf' \
		$(HOME)/.gnupg/ $(NIXUSER)@$(REMOTE_ADDR):~/.gnupg
	# SSH keys
	rsync -av -e '$(SSH_CMD)' \
		--exclude='environment' \
		$(HOME)/.ssh/ $(NIXUSER)@$(REMOTE_ADDR):~/.ssh

# Evaluate the host's config here and build it in the remote host's own store,
# printing the system's store path. Evaluating here records this checkout's
# commit (or its -dirty variant) as the system's configurationRevision; like
# every flake build, it sees only files git tracks. The build runs on the
# host, so a host of another architecture needs no local builder.
REMOTE_BUILD = NIX_SSHOPTS='$(SSH_PORT_OPT)' nix build --no-link --print-out-paths \
	--eval-store auto --store 'ssh-ng://$(NIXUSER)@$(REMOTE_ADDR)' \
	'$(MAKEFILE_DIR)\#nixosConfigurations.$(NIXNAME).config.system.build.toplevel'

.PHONY: remote/build
remote/build: remote/check-addr remote/check-name ## Build the host's config on the remote host; prints its store path
	@$(REMOTE_BUILD)

# Make the built system the boot default and activate it. Activation runs in
# a transient unit, as nixos-rebuild does, so a dropped ssh session cannot
# stop it halfway.
.PHONY: remote/switch
remote/switch: remote/check-addr remote/check-name ## Build on the remote host, then switch to it
	system=$$($(REMOTE_BUILD)) && \
	$(SSH_CMD) $(NIXUSER)@$(REMOTE_ADDR) " \
		sudo nix-env -p /nix/var/nix/profiles/system --set $$system && \
		sudo systemd-run --unit=remote-switch --collect --quiet --pipe --wait \
			--service-type=exec -E LOCALE_ARCHIVE \
			$$system/bin/switch-to-configuration switch \
	"

# Activate without a boot entry, and revert unless this machine can still
# reach the host afterwards. The host builds the config, receives
# guarded-test.sh in /run, and activates in a detached unit, so a dropped ssh
# session cannot stop activation halfway.
# The loop then confirms over fresh connections (ControlPath=none: an
# existing master socket would hide a config that blocks new logins). With
# no confirmation in 120 seconds the host re-activates the system it was
# running, so a config that kills the network undoes itself.
.PHONY: remote/test
remote/test: remote/check-addr remote/check-name ## Build on the remote host, activate without a boot entry; reverts unless reachable
	system=$$($(REMOTE_BUILD)) && \
	$(SSH_CMD) $(NIXUSER)@$(REMOTE_ADDR) \
		"sudo tee /run/guarded-test.sh >/dev/null && sudo bash /run/guarded-test.sh start $$system" \
		<$(MAKEFILE_DIR)/modules/guarded-test.sh
	@for try in $$(seq 60); do \
		$(SSH_CMD) -o ControlPath=none -o ConnectTimeout=5 $(NIXUSER)@$(REMOTE_ADDR) \
			"sudo bash /run/guarded-test.sh confirm"; \
		case $$? in 0) exit 0 ;; 2) exit 1 ;; esac; \
		sleep 5; \
	done; \
	echo "error: could not confirm; the host reverts by itself"; exit 1

.PHONY: remote/deploy
remote/deploy: remote/test remote/switch ## Test, then switch a remote host (NIXNAME=<host>)

# Build the VMware VMDK and print its /nix/store path. No `result`
# symlink (--no-link), so old builds GC automatically without manual
# `rm result` first.
.PHONY: vm/image
vm/image: ## Build a VMware VMDK; prints /nix/store path
	@nix build --no-link --print-out-paths ".#nixosConfigurations.$(NIXNAME).config.system.build.vmwareImage"

# Create or refresh a VMware Fusion VM bundle from the built VMDK.
# Always overwrites the disk; only writes the .vmx template if missing
# so manual Fusion-side edits survive.
.PHONY: vm/launch
VM_NAME ?= dev
VM_BUNDLE_DIR ?= $(HOME)/Virtual Machines.localized
VM_BUNDLE = $(VM_BUNDLE_DIR)/$(VM_NAME).vmwarevm
vm/launch: ## Build VMDK and drop into a Fusion .vmwarevm bundle
	@mkdir -p "$(VM_BUNDLE)"
	@IMG=$$($(MAKE) --no-print-directory vm/image) && \
		cp -f "$$IMG"/*.vmdk "$(VM_BUNDLE)/$(VM_NAME).vmdk"
	@chmod u+w "$(VM_BUNDLE)/$(VM_NAME).vmdk"
	@[ -f "$(VM_BUNDLE)/$(VM_NAME).vmx" ] || \
		cp "$(MAKEFILE_DIR)/modules/hosts/$(VM_NAME).vmx" "$(VM_BUNDLE)/$(VM_NAME).vmx"
	@echo "VM bundle: $(VM_BUNDLE)"
	@echo "Start: open '$(VM_BUNDLE)'   or   vmrun start '$(VM_BUNDLE)/$(VM_NAME).vmx'"

# Build a Google Compute Engine image (a GCS-uploadable tarball). Assembled
# by systemd-repart — no KVM needed, any builder of the right arch works:
# aarch64 on the Mac's linux-builder, x86_64 in CI or on an x86_64 box.
GCE_ARCH ?= x86_64-linux
.PHONY: gce/image
gce/image: ## Build a GCE image; prints /nix/store path (GCE_ARCH=x86_64-linux|aarch64-linux)
	@nix build --no-link --print-out-paths ".#packages.$(GCE_ARCH).gce-image"

# Upload the built image to a GCS bucket and register it as a Compute image.
# Set GCE_BUCKET and GCE_PROJECT. gcloud/gsutil run via nix (no local install).
# GCE resource names forbid underscores, so the arch is dash-mangled.
# Standard GCP image lifecycle: each upload registers a uniquely
# timestamped image inside a stable per-arch family (one shared family
# would mix arches — --image-family resolves to the family's newest image
# regardless of architecture). Instances reference the family and always
# get the newest image; older ones stay behind for rollback.
GCE_IMAGE_FAMILY ?= nixos-$(subst _,-,$(GCE_ARCH))
GCE_IMAGE_NAME ?= $(GCE_IMAGE_FAMILY)-$(shell date -u +%Y%m%d-%H%M%S)
# GVNIC (both arches) lets instances attach the gVNIC NIC that newer
# machine series use or require (C3/C3D/H3/N4 on x86_64, C4A on aarch64)
# for higher network bandwidth; the image kernel carries the gve driver
# as a module, and virtio-net instances are unaffected.
# Confidential VM feature tags (x86_64 only: SEV on N2D/C2D, SEV-SNP on
# N2D/C3D, TDX on C3) so instances can launch with hardware memory
# encryption. The stock nixpkgs kernel carries the guest support
# (AMD_MEM_ENCRYPT, SEV_GUEST, INTEL_TDX_GUEST; live migration and TDX need
# kernel >= 6.6). The SNP (C3D) and TDX (C3) machine series additionally
# require GVNIC, registered above.
GCE_GUEST_OS_FEATURES = UEFI_COMPATIBLE,GVNIC
ifeq ($(GCE_ARCH),x86_64-linux)
GCE_GUEST_OS_FEATURES := $(GCE_GUEST_OS_FEATURES),SEV_CAPABLE,SEV_LIVE_MIGRATABLE_V2,SEV_SNP_CAPABLE,TDX_CAPABLE
endif
.PHONY: gce/upload
gce/upload: ## Upload + register the GCE image (set GCE_BUCKET, GCE_PROJECT)
	@test -n "$(GCE_BUCKET)" || { echo "set GCE_BUCKET=<gcs-bucket>"; exit 1; }
	@test -n "$(GCE_PROJECT)" || { echo "set GCE_PROJECT=<gcp-project>"; exit 1; }
	IMG=$$($(MAKE) --no-print-directory gce/image) && \
		TARBALL=$$(ls "$$IMG"/*.tar.gz) && \
		nix run nixpkgs#google-cloud-sdk -- storage cp "$$TARBALL" "gs://$(GCE_BUCKET)/" && \
		nix run nixpkgs#google-cloud-sdk -- compute images create "$(GCE_IMAGE_NAME)" \
			--project "$(GCE_PROJECT)" \
			--family "$(GCE_IMAGE_FAMILY)" \
			--labels=git-rev=$$(git -C "$(MAKEFILE_DIR)" describe --always --dirty),built=$$(date -u +%Y-%m-%d) \
			--guest-os-features=$(GCE_GUEST_OS_FEATURES) \
			--platform-key-file="$$IMG/cert.der" \
			--key-exchange-key-file="$$IMG/cert.der" \
			--signature-database-file="$$IMG/cert.der" \
			--source-uri "gs://$(GCE_BUCKET)/$$(basename "$$TARBALL")"

# Build the NixOS container image as an OCI archive and print its /nix/store
# path. aarch64 by default because Apple's `container` is Apple silicon only;
# podman on an x86_64 host wants the other arch. The rootfs tarball that
# docker and podman import is `container-server` in the same package set.
# CONTAINER_IMAGE picks the variant: container-server is the lean image,
# container-server-dev adds nix and the rebuild tools.
CONTAINER_ARCH ?= aarch64-linux
CONTAINER_IMAGE ?= container-server
.PHONY: container/image
container/image: ## Build the container OCI archive; prints /nix/store path (CONTAINER_ARCH=aarch64-linux|x86_64-linux, CONTAINER_IMAGE=container-server|container-server-dev)
	@nix build --no-link --print-out-paths ".#packages.$(CONTAINER_ARCH).$(CONTAINER_IMAGE)-oci"

# Write a software bill of materials for the container image: every store
# path in the system the image holds, with name, version and CPE, in
# CycloneDX, SPDX and CSV form. sbomnix evaluates the flake itself, so the
# list always matches what `container/image` builds from the same checkout.
SBOM_DIR ?= sbom
.PHONY: container/sbom
container/sbom: ## Write an SBOM of the container image into ./sbom (CycloneDX, SPDX, CSV)
	@mkdir -p "$(SBOM_DIR)"
	nix run --inputs-from . nixpkgs#sbomnix -- \
		".#packages.$(CONTAINER_ARCH).$(CONTAINER_IMAGE)-system" \
		--cdx "$(SBOM_DIR)/$(CONTAINER_IMAGE).cdx.json" \
		--spdx "$(SBOM_DIR)/$(CONTAINER_IMAGE).spdx.json" \
		--csv "$(SBOM_DIR)/$(CONTAINER_IMAGE).csv"

# Load the built archive into Apple's container runtime. `image load` replaces
# an existing tag, so a rebuild needs no cleanup first. Run it with
# `container run --cap-add SYS_ADMIN $(CONTAINER_IMAGE):latest`: SYS_ADMIN is
# what lets the NixOS activation script mount /run.
.PHONY: container/load
container/load: ## Build the OCI archive and load it into Apple's `container`
	@IMG=$$($(MAKE) --no-print-directory container/image) && \
		container image load -i "$$IMG"

# Boot the image as a container. SYS_ADMIN is what lets the NixOS activation
# script mount /run; without it the system comes up degraded. Replaces any
# container of the same name, so a rebuild-and-run cycle needs no cleanup.
CONTAINER_NAME ?= nixos
.PHONY: container/run
container/run: container/load ## Build, load and boot the container (CONTAINER_NAME=nixos)
	container rm -f "$(CONTAINER_NAME)" >/dev/null 2>&1 || true
	container run -d --name "$(CONTAINER_NAME)" --cap-add SYS_ADMIN $(CONTAINER_IMAGE):latest

# Open a shell inside the running container. The image has no /bin/sh until
# the activation script creates one, and a non-login shell gets no PATH, so
# this is the system bash as a login shell.
.PHONY: container/shell
container/shell: ## Shell into the running container (CONTAINER_NAME=nixos)
	@container exec -it "$(CONTAINER_NAME)" /run/current-system/sw/bin/bash -l

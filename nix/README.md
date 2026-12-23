# Personal Nix configuration

Run these commands from the **repository root**. The parent flake is `./nix`.
It exposes standalone Home Manager configurations (`hwangsehyun@erin-hwang-mac`
and `hwanghyun3@penguin`), standalone Hjem configurations (`hwangsehyun` and
`hwanghyun3`), and the plain ARM64 NixOS system (including integrated Home Manager).
Building them does not switch the machine:

```sh
nix build --no-link './nix#homeConfigurations."hwangsehyun@erin-hwang-mac".activationPackage'   # Mac
nix build --no-link './nix#homeConfigurations."hwanghyun3@penguin".activationPackage'            # Chromebook
nix build --no-link './nix#nixosConfigurations.plain.config.system.build.toplevel'  # ARM64 Linux
nix build --no-link './nix#hjem-manifest'   # current system
```

After reviewing the build, both managers auto-detect the target on Mac and Chromebook:

```sh
home-manager switch --flake ./nix
nix run './nix#hjem' -- standalone switch --flake ./nix
```

The only NixOS output, `plain`, is an ARM64 reference build, not
an OrbStack machine configuration. It assumes UEFI, an ext4 root labeled `nixos`
and a FAT EFI partition labeled `EFI` mounted at `/boot`. Do not switch it onto
an existing machine without matching its storage, boot and login configuration.
For other hardware import `nixosModules.default` in your host's module list
alongside its own hardware configuration. Review the existing `aldur` account,
UID 1000, authorized key, passwordless sudo and immutable users before deployment.
Home Manager is integrated for that user; do not activate a second standalone
Home Manager generation for the same account.

Hjem is a **separate activation**. The existing default Hjem output targets
`hwangsehyun` (`/Users/hwangsehyun` on macOS, `/home/hwangsehyun` on Linux).
The NixOS Home Manager module targets `aldur`: do not switch Hjem
against that account without first resolving ownership of Git and Atuin settings.
For the confirmed Hjem account, in sh/bash/zsh:

```sh
config=$(nix build --no-link --print-out-paths './nix#hjem-config')
nix run './nix#hjem' -- standalone build --config "$config"
# Only when ready to apply to the real home:
nix run './nix#hjem' -- standalone switch --config "$config"
```

Edit `home/` for Home Manager packages and programs, `hjem/` for Hjem-managed
files and custom packages, and `npm-global/` for the shared npm manifest. Use
the parent lockfile for normal commands. The child locks remain available for
standalone use; editing a child lock does not update the parent's pins. When
updating, inspect `nix flake metadata ./nix` and review the parent lock diff.

The source import is from `sehyun-hwang/util-scripts` at
`2214d8b3d73ed67a691cf8867e7914e188474412`. See [Hjem notes](./hjem/README.md)
for helper setup. Keep old generations, Hjem state and the source checkout
until both machines have passed cutover; roll back each manager independently.

### Optional Mac cache and home dev shell

```sh
home-manager switch --flake ./nix#hwangsehyun --option extra-substituters 's3://nix-cache?profile=garage&region=garage&scheme=http&endpoint=erin-hwang-mac:3900' --option post-build-hook "$PWD/nix/home/upload-to-cache.sh"
home-manager switch --flake ./nix#hwangsehyun --option extra-substituters 's3://nix-cache?profile=garage-cloudflare&region=garage&endpoint=garage.3091977.xyz' --option post-build-hook "$PWD/nix/home/upload-to-cache.sh"
nix develop ./nix/home
```

### Verify Hjem without changing your home

From the repository root, with `OLD` pointing to the original `util-scripts`
checkout, compare both new entry points and run the disposable-home smoke test:

```sh
python3 nix/tests/compare-hjem.py "$OLD" ./nix ./nix/hjem
python3 nix/tests/compare-hjem.py "$OLD" ./nix ./nix/hjem --eval-only --system aarch64-linux
bash nix/hjem/tests/hjem-standalone.sh ./nix
```

The native comparison reads every managed file. Evaluation-only comparisons
cannot verify the bytes or behavior of Linux outputs that have not been built.

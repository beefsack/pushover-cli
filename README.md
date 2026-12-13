# pushover-cli

Lightweight, cross-platform CLI for the [Pushover](https://pushover.net/) Messages API backed only by `curl`.

- **Zero extra runtime dependencies**: uses `curl` on Linux/macOS (Bash 3.2+) and built-in `curl.exe` + PowerShell on Windows 10/11.
- **Safe by default**: never `eval`s messages, never `source`s config files, uses `--form-string` (leading `@`/`<` in messages are sent literally), and pipes credentials to `curl --config -` over stdin so tokens stay out of `argv`/`ps`.
- **Fails loudly with timeouts**: non-2xx HTTP responses print Pushover's JSON error body to stderr and exit non-zero, with 10s connect / 20s total timeouts.

## Installation

### Nix / NixOS

Run directly:

```sh
nix run github:beefsack/pushover-cli -- "Hello from Nix"
```

Install into your profile:

```sh
nix profile install github:beefsack/pushover-cli
```

Add to a NixOS or Home Manager flake:

```nix
{
  inputs.pushover-cli = {
    url = "github:beefsack/pushover-cli";
    inputs.nixpkgs.follows = "nixpkgs";
  };
}
```

Then either add `inputs.pushover-cli.packages.${pkgs.stdenv.hostPlatform.system}.default` to `home.packages` / `environment.systemPackages`, or apply `inputs.pushover-cli.overlays.default` and install `pkgs.pushover-cli`.

### macOS (Homebrew)

```sh
brew tap beefsack/pushover-cli https://github.com/beefsack/pushover-cli.git
brew install --HEAD beefsack/pushover-cli/pushover
```

### Windows (Scoop)

```powershell
scoop install https://raw.githubusercontent.com/beefsack/pushover-cli/main/bucket/pushover.json
```

Scoop creates shims automatically so `pushover` works in PowerShell, `cmd.exe`, and Git Bash.

### Manual install (no package manager)

**Linux / macOS:**

```sh
mkdir -p ~/.local/bin
curl -fsSL https://raw.githubusercontent.com/beefsack/pushover-cli/main/bin/pushover -o ~/.local/bin/pushover
chmod +x ~/.local/bin/pushover
```

Ensure `~/.local/bin` is on your `PATH`.

**Windows (PowerShell):**

```powershell
New-Item -ItemType Directory -Force "$env:USERPROFILE\bin" | Out-Null
curl.exe -fsSL https://raw.githubusercontent.com/beefsack/pushover-cli/main/bin/pushover.ps1 -o "$env:USERPROFILE\bin\pushover.ps1"
curl.exe -fsSL https://raw.githubusercontent.com/beefsack/pushover-cli/main/bin/pushover.cmd -o "$env:USERPROFILE\bin\pushover.cmd"
curl.exe -fsSL https://raw.githubusercontent.com/beefsack/pushover-cli/main/bin/pushover -o "$env:USERPROFILE\bin\pushover"
```

Add `%USERPROFILE%\bin` to your User `Path` environment variable.

## Configuration

Create `~/.config/pushover.conf` (`%USERPROFILE%\.config\pushover.conf` on Windows) and lock down permissions (`chmod 600` on Unix, or `icacls` on Windows):

```ini
token = YOUR_APP_TOKEN
user = YOUR_USER_KEY

# Optional per-machine defaults:
# title = my-laptop
# device = iphone
# sound = pushover
# priority = 0
```

Keys are case-insensitive (`TOKEN="..."` / `USER="..."` files from `pushover.sh` work without modification, and the file is parsed safely rather than sourced).

Precedence: **CLI flags > `PUSHOVER_*` environment variables > config file** (`-f`/`--config` > `PUSHOVER_CONFIG` > default path).

Supported environment variables: `PUSHOVER_CONFIG`, `PUSHOVER_TOKEN`, `PUSHOVER_USER`, `PUSHOVER_TITLE`, `PUSHOVER_DEVICE`, `PUSHOVER_PRIORITY`, `PUSHOVER_SOUND`, `PUSHOVER_API_URL`.

## Usage

```sh
pushover "Build finished"
pushover -t "$(hostname -s)" -p 1 -s bike "Deploy complete"
pushover -d iphone -d ipad "Targeted alert"
pushover -p 2 -r 60 -e 3600 -c https://example.com/ack "Disk full"
pushover --html "<b>Backup</b> finished"
pushover -A ./chart.png "Nightly metrics"
echo "Tests failed" | pushover -t "CI"
pushover -m ./summary.txt
```

Run `pushover --help` for the full list of options.

## Testing

```sh
python3 tests/test_cli.py ./bin/pushover
nix flake check
```

## License

[MIT](LICENSE)

{
  config,
  lib,
  pkgs,
  ...
}:

let
  # Public half of the Secretive (Secure Enclave) key: GitHub auth and commit
  # signing.
  gitSshKey = "ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBITgs3/7KEeyKAV5h2+K7zoMMIGKIDzpLTY/hEjLEjIQUTnDtZG8jlDMbDKCEK62rkvl1omdQWoTMjdypg0Znrw=";
  # Signed commits before 2026-10-26; kept so they still verify.
  oldGitSshKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIENGgSzne1Wl2M5z+pOPcTTi9ebGdP03JwO4JUbiYTO3";
  secretiveAgent = "$HOME/Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data/socket.ssh";
  gitEmail = "alisher@yeginbay.com";
  # restic against B2; repo URL and secrets come from the login keychain
  # (service restic-b2). Execs the signed copy so Full Disk Access applies.
  resticB2 = pkgs.writeShellScriptBin "restic-b2" ''
    kc() { /usr/bin/security find-generic-password -s restic-b2 -a "$1" -w; }
    export RESTIC_REPOSITORY="$(kc repo)"
    export AWS_ACCESS_KEY_ID="$(kc key-id)"
    export AWS_SECRET_ACCESS_KEY="$(kc key)"
    export RESTIC_PASSWORD_COMMAND="/usr/bin/security find-generic-password -s restic-b2 -a password -w"
    exec "/Library/Application Support/restic/restic" "$@"
  '';
  # Health check for the restic agents; --deep also reads back 5% of the data.
  backupStatus = pkgs.writeShellScriptBin "backup-status" ''
    fail=0
    ok() { printf '\033[32m✓\033[0m %s\n' "$1"; }
    bad() { printf '\033[31m✗\033[0m %s\n' "$1"; fail=1; }

    for agent in restic-backup restic-prune; do
      info=$(launchctl print "gui/$(id -u)/org.nix-community.home.$agent" 2>/dev/null) \
        || { bad "$agent: not loaded"; continue; }
      code=$(printf '%s\n' "$info" | sed -n 's/^[[:space:]]*last exit code = //p')
      case "$code" in
        0) ok "$agent: last run exited 0" ;;
        *never*) ok "$agent: loaded, not run since login" ;;
        *) bad "$agent: last exit $code (see ~/Library/Logs/$agent.log)" ;;
      esac
    done

    # Prune runs weekly; its log is rewritten each run.
    plog="$HOME/Library/Logs/restic-prune.log"
    if [ -f "$plog" ]; then
      days=$(( ($(date +%s) - $(stat -f %m "$plog")) / 86400 ))
      if [ "$days" -le 8 ]; then ok "prune/check: ran $days day(s) ago"; else bad "prune/check: last ran $days days ago"; fi
    else
      bad "prune/check: no log yet"
    fi

    latest=$(${lib.getExe resticB2} snapshots --latest 1 --json 2>&1) \
      || { bad "repo: unreachable: $latest"; exit 1; }
    ts=$(printf '%s' "$latest" | ${lib.getExe pkgs.jq} -r 'map(.time) | max // empty')
    if [ -z "$ts" ]; then
      bad "repo: no snapshots"
    else
      # 2026-11-22T12:00:03.123+01:00 -> 2026-11-22T12:00:03+0100
      norm=$(printf '%s' "$ts" | sed -E 's/\.[0-9]+//; s/Z$/+00:00/; s/([+-][0-9]{2}):([0-9]{2})$/\1\2/')
      age=$(( ($(date +%s) - $(date -j -f '%Y-%m-%dT%H:%M:%S%z' "$norm" +%s)) / 3600 ))
      if [ "$age" -le 36 ]; then ok "latest snapshot: $age h ago"; else bad "latest snapshot: $age h ago"; fi
    fi

    if [ "''${1:-}" = "--deep" ]; then
      echo "reading back 5% of repo data..."
      if ${lib.getExe resticB2} check --read-data-subset=5%; then ok "deep check passed"; else bad "deep check failed"; fi
    fi

    exit $fail
  '';
  aporeticNerdFont = pkgs.stdenvNoCC.mkDerivation {
    pname = "aporetic-nerd-font";
    version = "0-unstable-2025-10-14";
    src = pkgs.fetchFromGitHub {
      owner = "Echinoidea";
      repo = "Aporetic-Nerd-Font";
      rev = "88ae58addaa9240cf329b389afb21338748ec749";
      hash = "sha256-wvzjwnLeaabfhjZCfGpqolalBslcI5oFAdwuQG9VbBI=";
    };
    installPhase = "install -Dm644 *.ttf -t $out/share/fonts/truetype";
  };
  logPath = name: "${config.home.homeDirectory}/Library/Logs/${name}.log";
  # Runs a shell command; on failure, posts a macOS notification pointing at the log.
  notifyOnFailure =
    name: cmd:
    pkgs.writeShellScript name ''
      {
        ${cmd}
      } || {
        status=$?
        /usr/bin/osascript -e "display notification \"Exit $status. See ~/Library/Logs/${name}.log\" with title \"${name} failed\""
        exit $status
      }
    '';
in
{
  home.username = "alisher";
  home.homeDirectory = "/Users/alisher";
  home.stateVersion = "25.11";

  home.packages = with pkgs; [
    # shell utilities
    neovim
    sesh # tmux session manager; picker on prefix+s (config/tmux.conf)
    bat
    eza
    ripgrep
    fastfetch
    macism
    bottom # system monitor (btm)

    # dev
    bun
    fnm
    uv
    rustup
    ruff
    ty
    shfmt
    lua-language-server
    nixd # Nix LSP (nvim lsp.lua)
    nixfmt # Nix formatter, run by nixd on save
    stylua # Lua formatter (.stylua.toml), runs as an LSP on save
    tree-sitter # nvim-treesitter (main) builds parsers with it
    luarocks
    oxfmt
    git-xet
    jujutsu
    hunk

    # documents / media
    pandoc
    hugo
    imagemagick
    exiftool
    poppler-utils
    djvulibre
    mpv

    # Typst: compiler, language server and formatter.
    typst
    tinymist
    typstyle
    websocat # typst-preview.nvim talks to tinymist over it
    pngpaste # img-clip.nvim reads clipboard images with it

    # R plus the "recommended" packages the official installer bundles.
    # Add CRAN packages to the list (install.packages() won't persist).
    (rWrapper.override {
      packages = with rPackages; [
        boot
        class
        cluster
        codetools
        foreign
        KernSmooth
        lattice
        MASS
        Matrix
        mgcv
        nlme
        nnet
        rpart
        spatial
        survival
        ggplot2
      ];
    })

    # apps (copied to ~/Applications/Home Manager Apps)
    anki-bin
    slack
    # fonts
    aporetic
    aporeticNerdFont
    nerd-fonts.d2coding

    # misc
    restic
    resticB2
    backupStatus
    rage
    (buildGoModule rec {
      pname = "tle";
      version = "1.2.0";
      src = fetchFromGitHub {
        owner = "drand";
        repo = "tlock";
        rev = "v${version}";
        hash = "sha256-3qO5xGcKj7m033B/lWoeewUf9XbiY+GrQFBBuymOXzo=";
      };
      vendorHash = "sha256-gy2aPcOrhN1M27qYiqRvNjy987Oh7/MHMvbRLEpV3Iw=";
      subPackages = [ "cmd/tle" ];
      meta.mainProgram = "tle";
    })
  ];

  programs.fish = {
    enable = true;
    shellInit = ''
      set -g fish_greeting
      set -gx EDITOR nvim
      set -gx BUN_INSTALL $HOME/.bun
      # Set every time so tmux panes can't keep a stale agent path.
      set -gx SSH_AUTH_SOCK ${secretiveAgent}
    '';
    interactiveShellInit = ''
      fnm env --use-on-cd --shell fish | source
    '';
    shellAliases = {
      ls = "eza --all --long --group --group-directories-first --icons --header --time-style long-iso";
      grt = ''cd "$(git rev-parse --show-toplevel)"'';
      cat = "bat";
      emptytrash = "osascript -e 'tell application \"Finder\" to empty trash'";
    };
  };

  # `nh darwin switch` rebuilds this flake; path: includes untracked files.
  programs.nh = {
    enable = true;
    flake = "path:/private/etc/nix-darwin";
  };

  home.sessionPath = [
    "$HOME/.bun/bin"
    "$HOME/.cargo/bin"
    "$HOME/.local/bin"
  ];
  # Appended to $PATH itself so Nix-provided tools take precedence over Homebrew's.
  programs.fish.loginShellInit = ''
    fish_add_path --path --append /opt/homebrew/bin
  '';

  programs.fzf.enable = true;
  programs.starship.enable = true;
  programs.zoxide = {
    enable = true;
    options = [
      "--cmd"
      "cd"
    ];
  };

  programs.git = {
    enable = true;
    lfs.enable = true;
    ignores = [
      "**/.claude/.cc-writes/"
      "**/.claude/settings.local.json"
    ];
    signing = {
      format = "ssh";
      key = "key::${gitSshKey}";
      signByDefault = true;
    };
    settings = {
      user.name = "Alisher Yeginbay";
      user.email = gitEmail;
      # Lets `git log --show-signature` verify my own commits.
      gpg.ssh.allowedSignersFile = "${pkgs.writeText "allowed_signers" ''
        ${gitEmail} ${gitSshKey}
        ${gitEmail} ${oldGitSshKey}
      ''}";
      init.defaultBranch = "main";
      lfs.concurrenttransfers = 3;
      "lfs \"customtransfer.xet\"" = {
        path = "git-xet";
        args = "transfer";
        concurrent = true;
      };
    };
  };

  # Pager for git diffs; picks light/dark colors from the terminal.
  programs.delta = {
    enable = true;
    enableGitIntegration = true;
    options = {
      navigate = true; # n/N jump between files
      line-numbers = true;
    };
  };

  # SSH keys live in the Secure Enclave via Secretive, which serves them
  # through its agent.
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    # No IdentityFile: ssh offers the keys the agent holds.
    settings."*".IdentityAgent =
      "~/Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data/socket.ssh";
  };

  programs.gh = {
    enable = true;
    settings = {
      git_protocol = "https";
      aliases.co = "pr checkout";
    };
  };

  programs.claude-code = {
    enable = true;
    package = null; # installed as a Homebrew cask (darwin.nix)
    settings = {
      tui = "fullscreen";
      theme = "auto";
      promptSuggestionEnabled = false;
      awaySummaryEnabled = false;
    };
  };

  programs.ghostty = {
    enable = true;
    package = pkgs.ghostty-bin;
    settings = {
      shell-integration = "fish";
      shell-integration-features = "sudo,ssh-env";
      # D2Coding covers Korean glyphs missing from Aporetic.
      font-family = [
        "AporeticSansMonoNerdFont"
        "D2KodingLigature Nerd Font Mono"
      ];
      font-size = 16;
      keybind = [ "shift+enter=text:\\n" ];
      window-save-state = "always";
      macos-option-as-alt = true;
      theme = "dark:Modus Vivendi,light:Modus Operandi";
    };
  };

  # Out-of-store symlink so lazy.nvim can still write lazy-lock.json.
  xdg.configFile."nvim".source = config.lib.file.mkOutOfStoreSymlink "/etc/nix-darwin/config/nvim";

  programs.tmux = {
    enable = true;
    prefix = "C-a";
    baseIndex = 1;
    mouse = false;
    terminal = "tmux-256color";
    escapeTime = 0;
    focusEvents = true;
    historyLimit = 50000;
    plugins = with pkgs.tmuxPlugins; [
      sensible
      resurrect
      continuum # auto-saves via resurrect; restore is off
      yank
      vim-tmux-navigator
    ];
  };
  # Placed before the plugins (which home-manager loads at order 1000):
  # continuum hooks its auto-save into status-right, so status-right has to
  # be set before it loads or the hook gets overwritten.
  xdg.configFile."tmux/tmux.conf".text = lib.mkOrder 600 (builtins.readFile ./config/tmux.conf);

  # Out-of-store so preset edits apply without a rebuild.
  xdg.configFile."sesh/sesh.toml".source =
    config.lib.file.mkOutOfStoreSymlink "/etc/nix-darwin/config/sesh.toml";

  # Daily at noon; launchd runs a missed job on wake.
  launchd.agents.restic-backup = {
    enable = true;
    config = {
      ProgramArguments = [
        "${notifyOnFailure "restic-backup" ''
          ${lib.getExe resticB2} backup --retry-lock 30m --exclude-caches \
            "$HOME/Records" \
            "$HOME/flashcards" \
            "$HOME/notes" \
        ''}"
      ];
      StartCalendarInterval = [
        {
          Hour = 12;
          Minute = 0;
        }
      ];
      LowPriorityIO = true;
      ProcessType = "Background";
      StandardOutPath = logPath "restic-backup";
      StandardErrorPath = logPath "restic-backup";
    };
  };

  # Weekly: drop old snapshots, then verify the repo.
  launchd.agents.restic-prune = {
    enable = true;
    config = {
      ProgramArguments = [
        "${notifyOnFailure "restic-prune" ''
          ${lib.getExe resticB2} forget --retry-lock 30m --prune \
            --keep-daily 7 --keep-weekly 4 --keep-monthly 12 &&
          ${lib.getExe resticB2} check
        ''}"
      ];
      StartCalendarInterval = [
        {
          Weekday = 0;
          Hour = 13;
          Minute = 0;
        }
      ];
      LowPriorityIO = true;
      ProcessType = "Background";
      StandardOutPath = logPath "restic-prune";
      StandardErrorPath = logPath "restic-prune";
    };
  };

  # Language keys: kanata (config/kanata.kbd) sends F13-F17 on ` + 1..5/q and
  # switches its own layer; skhd switches the input source to match.
  # Runs the copy darwin.nix installs and signs at a fixed path, so its
  # Device Control and Data Access permission survives skhd updates.
  services.skhd = {
    enable = true;
    config = ''
      f13 : ${lib.getExe pkgs.macism} com.apple.keylayout.ABC
      f14 : ${lib.getExe pkgs.macism} com.apple.keylayout.Russian
      f15 : ${lib.getExe pkgs.macism} com.apple.inputmethod.Korean.2SetKorean
      f16 : ${lib.getExe pkgs.macism} com.apple.keylayout.Kazakh
      f17 : ${lib.getExe pkgs.macism} com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese

      # Disable the macOS app switcher
      cmd - tab : true
      cmd + shift - tab : true

      # Disable minimize
      cmd - m : true
    '';
  };
  launchd.agents.skhd.config.ProgramArguments = lib.mkForce [
    "/Library/Application Support/skhd/skhd"
  ];

  # Rift tiling WM (installed by Homebrew in darwin.nix).
  # Out-of-store symlink so hot reload and Rift's Settings window work.
  xdg.configFile."rift/config.toml".source =
    config.lib.file.mkOutOfStoreSymlink "/etc/nix-darwin/config/rift.toml";
  launchd.agents.rift = {
    enable = true;
    config = {
      ProgramArguments = [ "/opt/homebrew/bin/rift" ];
      RunAtLoad = true;
      KeepAlive = true;
      ProcessType = "Interactive";
      EnvironmentVariables.LANG = "en_US.UTF-8";
      StandardOutPath = logPath "rift";
      StandardErrorPath = logPath "rift";
    };
  };

  # Espanso text expansion (installed by Homebrew in darwin.nix, so the
  # Accessibility grant survives updates). JSON is valid YAML.
  xdg.configFile."espanso/config/default.yml".text = builtins.toJSON {
    search_shortcut = "off"; # frees Option+Space for Todoist
  };
  xdg.configFile."espanso/match/base.yml".text = builtins.toJSON {
    matches =
      lib.mapAttrsToList (trigger: replace: { inherit trigger replace; }) {
        ";web" = "https://yeginbay.com";
        ";lweb" = "https://yeginbay.localhost";
        ";li" = "https://linkedin.com/in/yeginbay";
        ";gh" = "https://github.com/alisheryeginbay";
        ";em" = gitEmail;
        ";x" = "https://x.com/alisheryeginbay";
        ";cal" = "https://cal.com/yeginbay";
        ";aisk.web" = "https://aisafetykz.org";
        ";aisk.li" = "https://linkedin.com/company/ai-safety-kz";
        ";aisk.ig" = "https://instagram.com/aisafetykz";
      }
      ++ [
        {
          trigger = ";date";
          replace = "{{date}}";
          vars = [
            {
              name = "date";
              type = "date";
              params.format = "%Y-%m-%d";
            }
          ];
        }
        {
          trigger = ";ldate";
          replace = "{{date}}";
          vars = [
            {
              name = "date";
              type = "date";
              params.format = "%B %-d, %Y";
            }
          ];
        }
      ];
  };
  launchd.agents.espanso = {
    enable = true;
    config = {
      ProgramArguments = [
        "/Applications/Espanso.app/Contents/MacOS/espanso"
        "launcher"
      ];
      RunAtLoad = true;
      KeepAlive = {
        Crashed = true;
        SuccessfulExit = false;
      };
      StandardOutPath = logPath "espanso";
      StandardErrorPath = logPath "espanso";
    };
  };

  # AirPlay Receiver off; it listens on all interfaces.
  targets.darwin.currentHostDefaults."com.apple.controlcenter".AirplayReceiverEnabled = false;

  # Screenshot folder (system.defaults.screencapture in darwin.nix).
  home.activation.screenshotDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "$HOME/Pictures/Screenshots"
  '';

  # Make macOS rescan Home Manager fonts.
  home.activation.refreshFonts = lib.hm.dag.entryAfter [ "linkGeneration" "onFilesChange" ] ''
    if [ -d "$HOME/Library/Fonts/HomeManager" ]; then
      run find "$HOME/Library/Fonts" -type d -exec touch {} +
    fi
  '';

  # Helium as default browser; skips set ones so macOS doesn't re-prompt.
  home.activation.defaultBrowser = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    for target in http https public.html public.xhtml; do
      if [ "$(${pkgs.duti}/bin/duti -d "$target" 2>/dev/null)" != "net.imput.helium" ]; then
        run ${pkgs.duti}/bin/duti -s net.imput.helium "$target" all
      fi
    done
  '';
}

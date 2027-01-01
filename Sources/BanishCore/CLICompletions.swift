import Foundation

public enum CLIShell: String, CaseIterable, Sendable {
    case zsh
    case bash
    case fish
}

/// Static shell completion scripts: commands and flags only, no hidden calls.
public enum CLICompletions {
    public static let commands = [
        "list", "info", "scan", "leftovers", "history", "doctor",
        "version", "completions", "help"
    ]

    public static let flags = [
        "--json", "--verbose", "--quiet", "--no-color", "--include-hidden",
        "--exclude", "--preserve-data", "--preserve-settings", "--dry-run",
        "--size", "--help", "--version"
    ]

    public static func script(for shell: String) -> String? {
        guard let shell = CLIShell(rawValue: shell.lowercased()) else { return nil }
        switch shell {
        case .zsh: return zsh
        case .bash: return bash
        case .fish: return fish
        }
    }

    private static let zsh = """
    #compdef banish-cli

    _banish-cli() {
      local -a commands options
      commands=(
        'list:Applications Banish can remove'
        'info:Show facts about one app'
        'scan:Files found for an app (name, bundle ID or path)'
        'leftovers:Files left by apps that are gone'
        'history:Removals recorded by Banish'
        'doctor:Check Banish setup and data'
        'version:Print the banish-cli version'
        'completions:Print a shell completion script'
        'help:Show usage'
      )
      options=(
        '--json[Print machine-readable JSON]'
        '--verbose[Print extra progress lines on stderr]'
        '--quiet[Suppress non-essential output]'
        '--no-color[Disable ANSI colours]'
        '--include-hidden[Include hidden candidates where applicable]'
        '--exclude=[Exclude an app by bundle ID or name]:bundle id or name:'
        '--preserve-data[Mark non-application, non-cache/log/savedState items as preserved]'
        '--preserve-settings[Mark preferences, support, containers and web items as preserved]'
        '--dry-run[Accepted and ignored; banish-cli is read-only]'
        '--size[Measure app sizes (list)]'
        '--help[Show help]'
        '--version[Print the banish-cli version]'
      )
      _arguments -C \\
        '1:command:->command' \\
        '*::argument:->args'
      case "$state" in
        command)
          _describe 'command' commands
          _arguments $options
          ;;
        args)
          _arguments $options '*:argument:'
          ;;
      esac
    }

    _banish-cli "$@"

    """

    private static let bash = """
    _banish_cli() {
        local cur prev commands flags
        COMPREPLY=()
        cur="${COMP_WORDS[COMP_CWORD]}"
        prev="${COMP_WORDS[COMP_CWORD-1]}"
        commands="list info scan leftovers history doctor version completions help"
        flags="--json --verbose --quiet --no-color --include-hidden --exclude --preserve-data --preserve-settings --dry-run --size --help --version"
        if [ "$COMP_CWORD" -le 1 ]; then
            COMPREPLY=( $(compgen -W "$commands $flags" -- "$cur") )
            return 0
        fi
        case "$prev" in
            --exclude)
                local apps
                apps="$("${COMP_WORDS[0]}" list --json 2>/dev/null | sed -n 's/.*"bundleID" : "\\([^"]*\\)".*/\\1/p')"
                COMPREPLY=( $(compgen -W "$apps" -- "$cur") )
                return 0
                ;;
        esac
        COMPREPLY=( $(compgen -W "$flags" -- "$cur") )
    }
    complete -F _banish_cli banish-cli
    complete -F _banish_cli banish

    """

    private static let fish = """
    complete -c banish-cli -f
    complete -c banish-cli -n "__fish_use_subcommand" -a list -d "Applications Banish can remove"
    complete -c banish-cli -n "__fish_use_subcommand" -a info -d "Show facts about one app"
    complete -c banish-cli -n "__fish_use_subcommand" -a scan -d "Files found for an app"
    complete -c banish-cli -n "__fish_use_subcommand" -a leftovers -d "Files left by apps that are gone"
    complete -c banish-cli -n "__fish_use_subcommand" -a history -d "Removals recorded by Banish"
    complete -c banish-cli -n "__fish_use_subcommand" -a doctor -d "Check Banish setup and data"
    complete -c banish-cli -n "__fish_use_subcommand" -a version -d "Print the banish-cli version"
    complete -c banish-cli -n "__fish_use_subcommand" -a completions -d "Print a shell completion script"
    complete -c banish-cli -n "__fish_use_subcommand" -a help -d "Show usage"
    complete -c banish-cli -l json -d "Print machine-readable JSON"
    complete -c banish-cli -l verbose -d "Print extra progress lines on stderr"
    complete -c banish-cli -l quiet -d "Suppress non-essential output"
    complete -c banish-cli -l no-color -d "Disable ANSI colours"
    complete -c banish-cli -l include-hidden -d "Include hidden candidates where applicable"
    complete -c banish-cli -l exclude -r -d "Exclude an app by bundle ID or name"
    complete -c banish-cli -l preserve-data -d "Preserve non-application, non-cache/log/savedState items"
    complete -c banish-cli -l preserve-settings -d "Preserve preferences, support, containers and web items"
    complete -c banish-cli -l dry-run -d "Accepted and ignored; banish-cli is read-only"
    complete -c banish-cli -l size -d "Measure app sizes (list)"
    complete -c banish-cli -l help -s h -d "Show help"
    complete -c banish-cli -l version -d "Print the banish-cli version"

    """
}

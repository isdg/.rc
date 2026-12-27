//! Shell completion. clap writes it, but knows nothing of paths: in zsh the
//! tree completes them.

use clap::Command;
use clap_complete::Shell;

const PATHS: &str = r#"
# The names below the part before the last slash. A name that holds more takes
# a slash, which goes again when you stop there.
_rcctl_path() {
    local line name about
    local -a more last
    compset -P '*/'
    for line in ${(f)"$(rcctl paths "${(Q)IPREFIX}" 2>/dev/null)"}; do
        name=${line%%$'\t'*} about=${line#*$'\t'}
        case $name in
            */) more+=( "${${${name%/}//\\/\\\\}//:/\\:}:$about" ) ;;
            *) last+=( "${${name//\\/\\\\}//:/\\:}:$about" ) ;;
        esac
    done
    _describe -t paths path more -q -S / -- last
}

"#;

/// What agents can be waited for; other facts take any value.
const STATES: &str = "(approve idle input rating running unknown)";

pub fn script(shell: Shell, command: &Command) -> String {
    // clap offers hidden commands all the same
    let shown = command.get_subcommands().filter(|c| !c.is_hide_set());
    let mut command = Command::new("rcctl")
        .version(env!("CARGO_PKG_VERSION"))
        .subcommands(shown.cloned());
    let mut out = Vec::new();
    clap_complete::generate(shell, &mut command, "rcctl", &mut out);
    let script = String::from_utf8_lossy(&out).into_owned();
    if shell != Shell::Zsh {
        return script;
    }
    let script = script
        .replace(":path:_default'", ":path:_rcctl_path'")
        .replace(":value:_default'", &format!(":value:{STATES}'"))
        .replace(":VALUE:_default'", &format!(":VALUE:{STATES}'"));
    // after the `#compdef` line, which has to come first
    let (first, rest) = script.split_once('\n').unwrap_or((&script, ""));
    format!("{first}\n{PATHS}{rest}")
}

#[cfg(test)]
mod tests {
    use super::*;
    use clap::CommandFactory;

    #[test]
    fn every_path_completes_from_the_tree() {
        let script = script(Shell::Zsh, &crate::Cli::command());
        assert!(script.starts_with("#compdef rcctl\n"));
        assert!(script.contains("':path:_rcctl_path'"));
        assert!(!script.contains("path:_default"), "clap's words changed");
        assert_eq!(script.matches(STATES).count(), 2);
    }

    #[test]
    fn the_command_behind_it_is_offered_nowhere() {
        for shell in [Shell::Bash, Shell::Zsh, Shell::Fish] {
            let script = script(shell, &crate::Cli::command());
            assert!(script.contains("status"), "{shell}");
            assert!(!script.contains("The names below a path,"), "{shell}");
            assert!(!script.contains(" paths completion"), "{shell}");
        }
    }
}

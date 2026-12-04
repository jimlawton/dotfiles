# Open one of the supervisor's status files in a rendered Neovim pane (md).
#   pane              ready-to-run.md
#   pane pr-status    pr-status.md (also: open-items, agent-status,
#                     jira-tickets, ready-to-run)
# open-items, ready-to-run and agent-status are editable: answer a decision
# with a "> Jim: ..." line and save to send it to the supervisor.
# pr-status and jira-tickets open read-only: refresh-status.py rebuilds them.
# Install: cp ~/nroc-scripts/supervisor/pane.fish ~/.config/fish/functions/

function pane --description 'Open a supervisor status file in md'
    set -l name ready-to-run
    set -q argv[1]; and set name $argv[1]
    set -l f ~/nroc-scripts/out/$name.md
    if not test -f $f
        echo "pane: no $f" >&2
        echo "pane: try ready-to-run, open-items, agent-status," \
            "pr-status or jira-tickets" >&2
        return 1
    end
    switch $name
        case pr-status jira-tickets
            md -R $f
        case '*'
            md $f
    end
end

complete -c pane -f -a 'ready-to-run open-items agent-status pr-status jira-tickets'

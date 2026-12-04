function today --description "Open today's Obsidian daily note in md"
    set -l notes ~/Obsidian/Notes/Daily\ Notes
    set -l f $notes/(date +%Y/%m)/"Daily "(date +%Y-%m-%d).md
    if not test -f $f
        python3 ~/.local/share/chezmoi/obsidian/daily-note.py; or return
    end
    if not test -f $f
        echo "today: daily-note.py didn't create $f" >&2
        return 1
    end
    md $f
end

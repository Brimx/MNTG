# Cargar únicamente con fish -C en la instancia privada de Foot.
if not status is-interactive; or not set -q MNTG_TERMINAL
    return
end

# Restablecer la paleta configurada en este PTY después de config.fish.
if isatty stdout
    for osc in 104 110 111 112 117
        printf '\033]%s\033\\' $osc
    end
end
if command -q starship
    if set -q MNTG_STARSHIP_CONFIG
        set -gx STARSHIP_CONFIG $MNTG_STARSHIP_CONFIG
    end
    starship init fish | source
end
function fish_greeting
    set -l malorian "$MNTG_TERMINAL"
    if set -q MNTG_MALORIAN_DIR
        set malorian "$MNTG_MALORIAN_DIR"
    else
        set malorian (path resolve "$MNTG_TERMINAL/../local/malorian")
    end
    if test -f "$malorian/malorian-color.png"; and string match -q 'foot*' "$TERM"
        command fastfetch --config "$MNTG_TERMINAL/fastfetch.jsonc" --logo "$malorian/malorian-color.png"
    else if test -f "$malorian/malorian-mask.png"; and string match -q 'foot*' "$TERM"
        set -l logo (command python3 -B "$MNTG_TERMINAL/malorian-tint.py" 2>/dev/null)
        if test -n "$logo"
            command fastfetch --config "$MNTG_TERMINAL/fastfetch.jsonc" --logo "$logo"
        else
            command fastfetch --config "$MNTG_TERMINAL/fastfetch.jsonc" --logo-type none
        end
    else
        command fastfetch --config "$MNTG_TERMINAL/fastfetch.jsonc" --logo-type none
    end
end
function mntg_btop
    command btop --config "$MNTG_TERMINAL/btop.conf" --themes-dir "$MNTG_TERMINAL/themes" $argv
end

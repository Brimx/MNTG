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
    set -l cols 80
    if isatty stdout
        set cols (tput cols 2>/dev/null; or echo 80)
    end
    set -l logo_args --logo-type none
    if test "$cols" -ge 68; and string match -q 'foot*' "$TERM"
        if test -f "$malorian/malorian-color.png"
            set logo_args --logo "$malorian/malorian-color.png"
        else if test -f "$malorian/malorian-mask.png"
            set -l logo (command python3 -B "$MNTG_TERMINAL/malorian-tint.py" 2>/dev/null)
            if test -n "$logo"
                set logo_args --logo "$logo"
            end
        end
    end
    command fastfetch --config "$MNTG_TERMINAL/fastfetch.jsonc" $logo_args
end
function mntg_btop
    command btop --config "$MNTG_TERMINAL/btop.conf" --themes-dir "$MNTG_TERMINAL/themes" $argv
end

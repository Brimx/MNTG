-- Orden de cada acción de teclado o gesto. Audio y brillo van directos, con los
-- mismos argumentos que actions.py; el reproductor activo lo elige mntg-daemon.
local direct = {
    ["volume-up"] = "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+",
    ["volume-down"] = "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-",
    mute = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle",
    ["mic-mute"] = "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle",
    ["brightness-up"] = "brightnessctl -c backlight set +5%",
    ["brightness-down"] = "brightnessctl -c backlight --min-value=1 set 5%-",
}
local media = { next = true, previous = true, ["play-pause"] = true, stop = true }

-- Con mono o ecualizador activos la salida predeterminada es un filtro; mntg-daemon
-- cambia el volumen de la física y conserva el balance.
local volume = { ["volume-up"] = true, ["volume-down"] = true, mute = true }

return function(name)
    local daemon = os.getenv("MNTG_DAEMON")
    if volume[name] and daemon and daemon ~= "" then
        return [["$MNTG_DAEMON" volume ]] .. name
    end
    if direct[name] then return direct[name] end
    if media[name] and daemon and daemon ~= "" then
        return [["$MNTG_DAEMON" media ]] .. name
    end
    return [[/usr/bin/python3 -I "$MNTG_ACTIONS" ]] .. name
end

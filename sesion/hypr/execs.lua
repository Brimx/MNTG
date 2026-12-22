-- Solo el supervisor conoce los procesos que pertenecen a este arranque.
hl.on("hyprland.start", function()
    hl.exec_cmd([[/usr/bin/python3 -I "$MNTG_READY"]])
end)

import QtQuick
Item {
    signal result(var request, var data)
    property var state: ({
        default_sink:"usb", default_source:"mic",
        sinks:[{name:"usb",description:"Auriculares USB",volume:68,mute:false,balance:0,channels:["front-left","front-right"]},
               {name:"speakers",description:"Altavoces",volume:44,mute:false,balance:0,channels:["front-left","front-right"]}],
        sources:[{name:"mic",description:"Micrófono interno",volume:62,mute:true}],
        streams:[{app:"Reproductor",index:7,target_name:"usb",volume:52,mute:false},
                 {app:"Firefox",index:9,target_name:"speakers",volume:26,mute:false}],
        effects:{available:true,mono:false,bands:[0,0,0,0,0],target:"usb"}
    })
    function send(req) {
        if (req.kind === "lyrics") {
            result(req, {state:"ready",synced:true,lines:[
                {time:0,text:"Work it, make it, do it, makes us"},
                {time:30,text:"Harder, better, faster, stronger"},
                {time:60,text:"More than ever, hour after hour"},
                {time:120,text:"Work is never over"},
                {time:150,text:"Work it, make it, do it, makes us"},
                {time:180,text:"Harder, better, faster, stronger"},
                {time:210,text:"More than ever, hour after hour"}]})
            return
        }
        const next = JSON.parse(JSON.stringify(state))
        const row = req.index !== undefined ? next.streams.find(s => s.index === req.index) :
            next.sinks.concat(next.sources).find(s => s.name === req.target)
        if (req.action === "defaultSink") next.default_sink = req.target
        if (req.action === "defaultSource") next.default_source = req.target
        if (req.action === "effects") next.effects = {available:true,mono:req.mono,bands:req.bands,target:next.default_sink}
        if (req.action === "move") row.target_name = req.target
        if (req.action === "balance") row.balance = req.value
        if (req.action.endsWith("Volume")) row.volume = req.value
        if (req.action.endsWith("Mute")) row.mute = req.value
        state = next
        result(req,next)
    }
}

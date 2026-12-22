import QtQuick

Item {
    signal result(var request, var data)
    property bool enabledWeather: false
    property var location: null
    property bool offline: false
    property int queries: 0
    function send(req) {
        if (req.action === "search") {
            queries++
            result(req, offline ? null : {results:req.query === "?" ? [] : [
                {name:"Bogotá", region:"Distrito Capital · Colombia", latitude:4.71, longitude:-74.07, timezone:"America/Bogota"}]})
            return
        }
        if (req.action === "set") {
            enabledWeather = req.enabled
            if (req.location !== undefined) location = req.location
        }
        const weather = enabledWeather && req.action === "get"
        if (weather) queries++
        result(req, {enabled:enabledWeather, location, stale:offline, configured:!!location,
            fetched_at:1797885000,
            reading:weather ? {
                current:{temperature:17, apparent:16, humidity:73, wind:11, code:3, time:"2026-12-21T12:30"},
                hourly:{time:Array.from({length:24}, (_,i) => "2026-12-"+(21+(i>=12?1:0))+"T"+String((12+i)%24).padStart(2,"0")+":00"),
                    temperature:[17,18,19,18,17,16,15,14,14,13,12,12,11,11,10,10,9,10,11,12,13,14,15,17],
                    precipitation:[15,20,35,70,80,60,38,20,10,5,5,5,5,0,0,5,10,15,20,20,30,45,50,55]},
                daily:{time:Array.from({length:7}, (_,i) => "2026-12-"+(21+i)),
                    minimum:[9,10,12,11,9,8,10], maximum:[19,18,20,21,18,17,19], code:[3,61,2,0,3,63,1]}
            } : null})
    }
}

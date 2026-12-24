section('Alarm ringing (new)');
scene('just started', function (dc) { Looks.alarm(dc, 'FAJR', 0, 30, 4, '5:42'); });
scene('walking, 18 of 30', function (dc) { Looks.alarm(dc, 'FAJR', 18, 30, 21, '5:42'); });
scene('30 reached', function (dc) { Looks.alarm(dc, 'FAJR', 30, 30, 30, '5:43'); });
section('First run / missed / muted');
scene('finding location', function (dc) { Looks.locating(dc, '10:42', 3); });
scene('missed', function (dc) { Looks.draw(dc, 0, 5, 0, 0, '0m', Looks.line(0, 5, 0), 'DHUHR AT 12:15', '7:02'); });
scene('muted warning', function (dc) { Looks.draw(dc, 0, 0, 1, 0.8, '2h 40m', ['Do Not Disturb is on. The alarm may stay silent.', 'DND IS ON'], 'ASR AT 3:40', '12:58'); });
var names = ['Sand ring', 'Horizon', 'Lantern', 'Eight-point star'];
var stages = [[0, 0.62, '1h 48m', 'calm'], [2, 0.12, '24m', 'warning'], [3, 0.04, '8m', 'last call'], [4, 0.5, '1h 2m', 'prayed']];
for (var look = 0; look < 4; look++) {
    section(names[look]);
    stages.forEach(function (st) {
        scene(st[3], function (dc) { Looks.draw(dc, look, st[0], 0, st[1], st[2], Looks.line(0, st[0], 0), 'DHUHR AT 12:15', '10:42'); });
    });
}

// Writes down what the Mac is playing, whichever app or website plays it. The ribbon,
// the dashboard and "music" read that file (~/.cache/rice/music/now), one value per line:
// state, title, artist, album, length, position, when that was, app id, app name, controls, speed.
//
// macOS tells only its own programs what is playing. This runs in osascript, which is
// one, and sleeps until something changes. "player listen" starts it (src/player.m).
ObjC.import('Foundation');
$.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
ObjC.bindFunction('MRMediaRemoteRegisterForNowPlayingNotifications', ['void', ['id']]);
const Request = $.NSClassFromString('MRNowPlayingRequest');
const folder = ObjC.unwrap($.NSHomeDirectory()) + '/.cache/rice/music/';
const ALONE = 600; // seconds nobody asked, after which it ends

const nothing = o => o === undefined || o === null || o.isNil();
const line = o => nothing(o) ? '' : String(ObjC.unwrap(o)).replace(/[\u0000-\u001f\u007f\u2028\u2029]+/g, ' ').trim().slice(0, 300);

function look() {
  const item = Request.localNowPlayingItem, info = nothing(item) ? null : item.nowPlayingInfo;
  const get = key => nothing(info) ? null : info.objectForKey('kMRMediaRemoteNowPlayingInfo' + key);
  const title = line(get('Title'));
  if (!title) return 'none\n';
  const when = get('Timestamp'), number = key => Number(line(get(key))) || 0;
  const at = nothing(when) ? Date.now() / 1000 : when.timeIntervalSince1970;
  const client = nothing(Request.localNowPlayingPlayerPath) ? null : Request.localNowPlayingPlayerPath.client;
  const commands = nothing(Request.localSupportedCommands) ? '' : ObjC.unwrap(Request.localSupportedCommands.description);
  return [
    Request.localIsPlaying ? 'playing' : 'paused', title, line(get('Artist')), line(get('Album')),
    number('Duration'), number('ElapsedTime'), at,
    client ? line(client.bundleIdentifier) : '', client ? line(client.displayName) : '',
    // like "NextTrack SetShuffleMode=1": what the app can do, and which mode it is in
    [...commands.matchAll(/MRCommandInfo: \w+, (\w+), enabled = 1, options = (?:\{[^}]*(?:Shuffle|Repeat)Mode = (\d))?/g)].map(m => m[1] + (m[2] ? '=' + m[2] : '')).join(' '),
    nothing(get('PlaybackRate')) ? 1 : number('PlaybackRate'),
  ].join('\n') + '\n';
}

let last = '';
function write() {
  let text;
  try { text = look(); } catch (e) { text = 'none\n'; }
  if (text === last) return;
  last = text;
  $(text).writeToFileAtomicallyEncodingError($(folder + 'now'), true, $.NSUTF8StringEncoding, $());
  const task = $.NSTask.alloc.init; // the ribbon shows it at once
  task.launchPath = '/bin/sh';
  task.arguments = $(['-c', 'PATH=/opt/homebrew/bin:$PATH; tmux list-clients -F "#{client_name}" 2>/dev/null | while read -r c; do tmux refresh-client -S -t "$c"; done']);
  task.launch;
}

function abandoned() {
  const facts = $.NSFileManager.defaultManager.attributesOfItemAtPathError($(folder + 'asked'), $());
  return nothing(facts) || -facts.objectForKey('NSFileModificationDate').timeIntervalSinceNow > ALONE;
}

ObjC.registerSubclass({
  name: 'RiceEar',
  methods: {
    // News comes in bursts, so it waits a moment and looks once
    'heard:': { types: ['void', ['id']], implementation: function () {
      $.NSObject.cancelPreviousPerformRequestsWithTargetSelectorObject(this, 'look:', $());
      this.performSelectorWithObjectAfterDelay('look:', $(), 0.06);
    } },
    'look:': { types: ['void', ['id']], implementation: write },
    'check:': { types: ['void', ['id']], implementation: () => { if (abandoned()) $.exit(0); } },
  },
});
const ear = $.RiceEar.alloc.init;
for (const what of ['InfoDidChange', 'ApplicationIsPlayingDidChange', 'ApplicationDidChange'])
  $.NSNotificationCenter.defaultCenter.addObserverSelectorNameObject(ear, 'heard:', `kMRMediaRemoteNowPlaying${what}Notification`, $());
$.MRMediaRemoteRegisterForNowPlayingNotifications($.NSOperationQueue.mainQueue.underlyingQueue);
$.NSTimer.scheduledTimerWithTimeIntervalTargetSelectorUserInfoRepeats(ALONE, ear, 'check:', $(), true);
write();
$.NSRunLoop.mainRunLoop.run;

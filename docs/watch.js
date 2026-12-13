const player = document.querySelector('#player');
const theater = player.querySelector('.theater');
const video = theater.querySelector('video');
const play = theater.querySelector('.play');
const error = theater.querySelector('.error');
const playback = theater.querySelector('.playback');
const transport = playback.querySelector('.transport');
const sound = playback.querySelector('.sound');
const captions = theater.querySelector('.captions');
const cue = theater.querySelector('.cue');
const description = theater.querySelector('.description');
let track = video.querySelector('track');
const trackError = theater.querySelector('.track-error');
const read = theater.querySelector('.read');
const announcement = theater.querySelector('.status');
const transcript = document.querySelector('#transcript');
const chapters = document.querySelector('.chapters');
const jumps = [...chapters.querySelectorAll('button')];
const options = [...document.querySelectorAll('nav a')];
const download = document.querySelector('.download');
const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
let selected;
let described = false;
let playRequest = 0;
let mutedForAutoplay = false;

function showChapter() {
  if (chapters.hidden) return;
  const active = jumps.findLast(button => Number(button.dataset.start) <= video.currentTime);
  if (active?.hasAttribute('aria-current')) return;
  for (const button of jumps) {
    if (button === active) button.setAttribute('aria-current', 'step');
    else button.removeAttribute('aria-current');
  }
}

function updateControls() {
  transport.textContent = video.ended ? 'Replay' : video.paused ? 'Resume' : 'Pause';
  sound.textContent = video.muted ? 'Unmute' : 'Mute';
}

function showPoster() {
  playRequest++;
  video.pause();
  if (mutedForAutoplay) video.muted = false;
  mutedForAutoplay = false;
  video.controls = false;
  video.preload = 'none';
  cue.hidden = true;
  // Keep the unloaded video out of the accessibility tree until Play.
  video.inert = true;
  play.hidden = false;
  playback.hidden = true;
  error.hidden = true;
  if (video.hasAttribute('src')) {
    video.removeAttribute('src');
    video.load();
  }
}

function setCaptions(source) {
  // A paused player's active cue can survive a change to track.src.
  const mode = track.track.mode;
  const next = track.cloneNode(false);
  next.src = source;
  next.addEventListener('error', () => {
    if (track !== next) return;
    trackError.hidden = false;
    updateCaptions();
  });
  trackError.hidden = true;
  track.track.mode = 'disabled';
  track.replaceWith(next);
  track = next;
  track.addEventListener('cuechange', updateCaptions);
  if (mode !== 'disabled') track.track.mode = mode;
  updateCaptions();
}

function setEdition() {
  const base = selected.dataset.file + (described ? '-described' : '');
  const title = selected.getAttribute('aria-label') + (described ? ', with audio description' : '');
  play.setAttribute('aria-label', 'Play ' + title);
  video.setAttribute('aria-label', title);
  description.setAttribute('aria-pressed', String(described));
  setCaptions(base + '.en.vtt');
  download.href = base + '.mp4?v=2';
  const name = selected.hash === '#reel' ? 'reel' : 'demo';
  download.querySelector('span').textContent = (described ? 'described ' : '') + name;
}

function selectVideo() {
  const next = options.find(option => option.hash === location.hash) || options[0];
  if (selected === next) return;
  const restoreFocus = player.contains(document.activeElement);
  const switching = Boolean(selected);
  selected = next;
  showPoster();
  for (const option of options) option.removeAttribute('aria-current');
  selected.setAttribute('aria-current', 'true');
  const reel = selected.hash === '#reel';
  theater.classList.toggle('reel', reel);
  chapters.hidden = reel;
  document.querySelector('.reel-note').hidden = !reel;
  transcript.querySelector('.demo-text').hidden = reel;
  transcript.querySelector('.reel-text').hidden = !reel;
  video.poster = selected.dataset.poster;
  setEdition();
  showChapter();
  download.hidden = false;
  theater.hidden = false;
  if (switching) announcement.textContent = selected.getAttribute('aria-label') + ' selected.';
  if (restoreFocus) play.focus();
}

function keepFocusVisible() {
  const focused = document.activeElement;
  if (!player.contains(focused)) return;
  const bounds = focused.getBoundingClientRect();
  if (bounds.top >= 4 && bounds.bottom <= innerHeight - 4) return;
  // A long, expanded transcript can push a chapter far below the video.
  if (chapters.contains(focused)) transport.focus({ preventScroll: true });
  document.activeElement.scrollIntoView({ block: 'nearest' });
}

async function playFrom(start) {
  const request = ++playRequest;
  const focusPlayer = document.activeElement === play;
  error.hidden = true;
  play.hidden = true;
  video.inert = false;
  video.controls = true;
  playback.hidden = false;
  if (focusPlayer) transport.focus({ preventScroll: true });
  video.scrollIntoView({ block: 'nearest' });
  keepFocusVisible();
  try {
    if (video.getAttribute('src') !== download.href || video.error) video.src = download.href;
    video.currentTime = start;
    await video.play();
  } catch (failure) {
    if (request !== playRequest || failure.name === 'AbortError') return;
    if (failure.name === 'NotAllowedError') {
      const focusControls = playback.contains(document.activeElement);
      showPoster();
      if (focusControls) play.focus();
    } else {
      error.hidden = false;
    }
  }
}

function toggleDescription() {
  // Each edition has one synced audio stream and its own English captions.
  const started = video.hasAttribute('src');
  const resume = !video.paused;
  const position = video.ended ? 0 : video.currentTime;
  playRequest++;
  video.pause();
  described = !described;
  if (described && mutedForAutoplay) video.muted = false;
  setEdition();
  if (!started) return;
  if (resume) {
    playFrom(position);
  } else {
    video.preload = 'auto';
    video.src = download.href;
    video.currentTime = position;
    updateControls();
  }
}

function updateCaptions() {
  const text = track.track;
  captions.setAttribute('aria-pressed', String(text.mode !== 'disabled'));
  cue.hidden = !play.hidden || text.mode !== 'hidden' || !trackError.hidden;
  cue.textContent = cue.hidden ? '' : Array.from(text.activeCues || [], item => item.text).join(' ');
}

// Keep page captions clear of the file list. Let the native player render them
// when the video leaves the page, or when the viewer uses its own CC menu.
function syncCaptionDisplay() {
  const fullscreen = document.fullscreenElement || video.webkitDisplayingFullscreen;
  if (track.track.mode !== 'disabled') {
    track.track.mode = fullscreen || document.pictureInPictureElement ? 'showing' : 'hidden';
  }
}
document.addEventListener('fullscreenchange', syncCaptionDisplay);
for (const event of ['webkitbeginfullscreen', 'webkitendfullscreen', 'enterpictureinpicture', 'leavepictureinpicture']) {
  video.addEventListener(event, syncCaptionDisplay);
}

document.querySelector('.skip').addEventListener('click', event => {
  event.preventDefault();
  (play.hidden ? transport : play).focus();
});
play.addEventListener('click', () => playFrom(0));
transport.addEventListener('click', () => {
  if (video.paused) playFrom(video.ended ? 0 : video.currentTime);
  else video.pause();
});
sound.addEventListener('click', () => { video.muted = !video.muted; });
description.addEventListener('click', toggleDescription);
captions.addEventListener('click', () => {
  track.track.mode = track.track.mode === 'disabled' ? 'hidden' : 'disabled';
  updateCaptions();
});
video.textTracks.addEventListener('change', updateCaptions);
video.addEventListener('loadedmetadata', () => {
  updateCaptions();
  keepFocusVisible();
});
read.addEventListener('click', () => {
  transcript.hidden = !transcript.hidden;
  read.setAttribute('aria-expanded', String(!transcript.hidden));
});
for (const jump of jumps) {
  jump.addEventListener('click', () => playFrom(Number(jump.dataset.start)));
}
video.addEventListener('error', () => { error.hidden = false; });
video.addEventListener('volumechange', () => {
  if (!video.muted) mutedForAutoplay = false;
  updateControls();
});
for (const event of ['play', 'pause', 'ended']) video.addEventListener(event, updateControls);
video.addEventListener('timeupdate', showChapter);
reduceMotion.addEventListener('change', () => {
  if (reduceMotion.matches) video.pause();
});
window.addEventListener('hashchange', selectVideo);
transcript.hidden = true;
selectVideo();

// A README click requests one play. Keep the page quiet for screen readers.
const entry = new URL(location.href);
if (entry.hash === '#demo' && entry.searchParams.get('autoplay') === '1') {
  entry.searchParams.delete('autoplay');
  history.replaceState(history.state, '', entry);
  if (!reduceMotion.matches) {
    mutedForAutoplay = true;
    video.muted = true;
    playFrom(0);
  }
}

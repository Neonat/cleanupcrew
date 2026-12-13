const theater = document.querySelector('.theater');
const video = theater.querySelector('video');
const play = theater.querySelector('.play');
const error = theater.querySelector('.error');
const chapters = theater.querySelector('.chapters');
const jumps = [...chapters.querySelectorAll('button')];
const options = [...document.querySelectorAll('nav a')];
const download = document.querySelector('.download');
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

function showPoster() {
  playRequest++;
  play.hidden = false;
  error.hidden = true;
  video.pause();
  if (mutedForAutoplay) video.muted = false;
  mutedForAutoplay = false;
  video.controls = false;
  // An empty video can be announced as a playback error before Play.
  video.inert = true;
  // Request only the poster until a visitor chooses Play or a chapter.
  if (video.hasAttribute('src')) {
    video.removeAttribute('src');
    video.load();
  }
}

function selectVideo() {
  const selected = options.find(option => option.hash === location.hash) || options[0];
  if (selected.hasAttribute('aria-current')) return;

  showPoster();
  for (const option of options) option.removeAttribute('aria-current');
  selected.setAttribute('aria-current', 'true');
  const reel = selected.hash === '#reel';
  const title = selected.getAttribute('aria-label');
  theater.classList.toggle('reel', reel);
  chapters.hidden = reel;
  theater.querySelector('.reel-note').hidden = !reel;
  play.setAttribute('aria-label', 'Play ' + title);
  video.setAttribute('aria-label', title);
  video.poster = selected.dataset.poster;
  showChapter();
  download.href = selected.dataset.file;
  download.querySelector('span').textContent = reel ? 'reel' : 'demo';
  download.hidden = false;
  theater.hidden = false;
}

async function playFrom(start, autoplay = false) {
  const request = ++playRequest;
  const focusPlayer = document.activeElement === play;
  error.hidden = true;
  play.hidden = true;
  video.inert = false;
  video.controls = true;
  if (focusPlayer) video.focus({ preventScroll: true });
  video.scrollIntoView({ block: 'nearest' });
  try {
    if (!video.hasAttribute('src') || video.error) video.src = download.href;
    video.currentTime = start;
    await video.play();
  } catch (failure) {
    if (request !== playRequest || failure.name === 'AbortError') return;
    if (failure.name !== 'NotAllowedError') {
      error.hidden = false;
    } else if (autoplay && !video.muted) {
      // Cross-site navigation may allow playback only without sound. Retry once.
      video.muted = true;
      mutedForAutoplay = true;
      return playFrom(start);
    } else {
      showPoster();
    }
  }
}

video.addEventListener('error', () => { error.hidden = false; });
video.addEventListener('volumechange', () => {
  if (!video.muted) mutedForAutoplay = false;
});
video.addEventListener('timeupdate', showChapter);
play.addEventListener('click', () => playFrom(0));
for (const jump of jumps) {
  jump.addEventListener('click', () => playFrom(Number(jump.dataset.start)));
}
window.addEventListener('hashchange', selectVideo);
selectVideo();

// Consume the README's play request once. Reloading and switching cuts stay manual.
const entry = new URL(location.href);
if (entry.hash === '#demo' && entry.searchParams.get('autoplay') === '1') {
  entry.searchParams.delete('autoplay');
  history.replaceState(history.state, '', entry);
  playFrom(0, true);
}

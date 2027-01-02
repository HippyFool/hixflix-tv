// HixFlix for LG and Samsung TVs. Added to Moonfin on 2027-01-02. MPL-2.0, like the rest of Moonfin for Smart TVs.
//
// Home is the HixFlix web app in a frame over the canvas. Its lg.js and tv.js work the remote, and ask here for what the
// page can't do: signing in as whoever is signed in on this TV, and playing, which is Moonfin's player.
import { createSignal } from 'solid-js'
import { isTizen } from '../platform.js'
import { api } from '../services/jellyfinApi.js'
import { keepScreenOn } from '../services/video.js'
import { releasePlayer } from '../services/remoteControl.js'
import { holdScreensaver, wake } from '../state/shell/idle.js'
import { requestExit } from '../state/shell/exit.js'
import { getStore } from '../state/store.js'
import { goHome } from '../ui/components/library/goHome.js'
import { pickEpisodePlayTarget } from '../utils/episodePlayTarget.js'
import { router } from '../app/router.js'

export const HIXFLIX_URL = import.meta.env.VITE_HIXFLIX_URL || 'https://hixflix.hicklepickle.com'
const SLOW_MS = 40000
// Jellyfin stops listing a screen it hasn't heard from in 15 minutes, and neither the page nor live sport talks to it.
const HELLO_MS = 5 * 60000

// 'opening', 'here' once the page shows itself, or 'lost'.
const [state, setState] = createSignal('opening')
export const pageState = state

let frame = null
let slow = null
let visible = false
let wanted = false
let asksToSignIn = false
let sport = false
let sportTurn = 0
let played = false
let turn = 0
let servers = []
let server = ''

const say = (m) => frame && frame.contentWindow && frame.contentWindow.postMessage({ hixflix: 1, ...m }, '*')

// The page is laid out 960 wide and drawn twice that size. A live channel gets the whole screen at its real size, so the
// TV's video layer has nothing to scale.
// Browsers from before 2021 get the size of a doubled frame wrong, so there the page always has the whole screen and
// doubles itself, which its name tells it to do. Samsung's don't always say which Chrome they are, so this asks for a
// feature that came after them.
const doublesItself = !(window.CSS && window.CSS.supports('aspect-ratio', '1'))
const layOut = () => {
  const full = sport || doublesItself
  frame.style.cssText =
    `position:fixed;left:0;top:0;border:0;z-index:10;background:#0B0E14;transform-origin:0 0;` +
    (full ? 'width:1920px;height:1080px;' : 'width:960px;height:540px;transform:scale(2);') +
    `visibility:${visible ? 'visible' : 'hidden'}`
}

const draw = () => {
  const on = wanted && state() === 'here'
  if (!frame || on === visible) return
  visible = on
  layOut()
  if (on) {
    frame.focus()
    if (frame.contentWindow) frame.contentWindow.focus()
    if (played) say({ do: 'resume' })
    played = false
  } else {
    frame.blur()
    window.focus()
  }
}

// Whether Home is the page on top, with nothing of the app's own over it.
export const showHome = (on) => {
  wanted = on
  draw()
}
export const isShowing = () => visible

export const open = () => {
  if (frame) frame.remove()
  visible = false
  sport = false
  asksToSignIn = false
  setState('opening')
  frame = document.createElement('iframe')
  frame.setAttribute('allow', 'autoplay; fullscreen; encrypted-media')
  if (doublesItself) frame.name = 'hixflix-big'
  frame.src = HIXFLIX_URL + '/lg'
  layOut()
  document.body.appendChild(frame)
  clearTimeout(slow)
  slow = setTimeout(() => state() === 'opening' && getStore().authenticated && setState('lost'), SLOW_MS)
}

// The Jellyfin this HixFlix uses, for the sign-in screen. Empty when HixFlix doesn't say in time.
export const movieServer = () =>
  server
    ? Promise.resolve(server)
    : new Promise((resolve) => {
        servers.push(resolve)
        setTimeout(() => resolve(''), 8000)
      })

// Someone is signed in on this TV now, maybe someone else.
export const signedIn = () => {
  if (state() !== 'here') {
    clearTimeout(slow)
    slow = setTimeout(() => state() === 'opening' && setState('lost'), SLOW_MS)
  }
  if (asksToSignIn) say({ do: 'start' })
  else if (name) sameUser()
}
let name = ''
const sameUser = () => {
  const user = getStore().user
  if (!user || !user.Name || user.Name.trim().toLowerCase() === name.trim().toLowerCase()) return true
  name = ''
  setState('opening')
  draw()
  say({ do: 'switch' })
  return false
}

const startable = { Movie: 1, Video: 1, MusicVideo: 1, Episode: 1, Recording: 1 }
const play = async (id) => {
  const mine = ++turn
  const fail = (words) => mine === turn && say({ do: 'say', words })
  try {
    let item = await api.getItem(id)
    if (item.Type === 'Series' || item.Type === 'Season') {
      const whole = item.Type === 'Series'
      const show = whole ? item.Id : item.SeriesId
      const [all, next] = await Promise.all([
        api.getEpisodes(show, whole ? null : item.Id),
        whole ? api.getNextUp(1, show).catch(() => null) : null,
      ])
      item = pickEpisodePlayTarget((all && all.Items) || [], (next && next.Items && next.Items[0]) || null)
      if (!item) return fail('No episodes of this are on HixFlix yet.')
    }
    if (!startable[item.Type]) return fail('Choose one of the titles inside this one to play.')
    if (mine !== turn || !wanted) return
    const data = item.UserData || {}
    const ticks = data.PlaybackPositionTicks || 0
    played = true
    router.to(`/player/${item.Id}`, { startPositionTicks: ticks, resume: ticks > 0 })
  } catch (e) {
    console.warn('[hixflix] play', e)
    fail("That didn't start. Try again in a minute.")
  }
}

// YouTube's own app plays trailers.
const noYouTube = () => say({ do: 'say', words: "YouTube didn't open. Check that its app is on this TV." })
const trailer = (url) => {
  const id = (/[?&]v=([\w-]{6,20})/.exec(url) || /(?:youtu\.be|embed)\/([\w-]{6,20})/.exec(url) || [])[1]
  if (id && isTizen() && window.tizen) return samsungTrailer(id)
  if (!id || !window.PalmServiceBridge) return say({ do: 'say', words: "That trailer can't play on this TV." })
  const bridge = new window.PalmServiceBridge()
  bridge.onservicecallback = (msg) => {
    let ok = false
    try {
      ok = JSON.parse(msg).returnValue
    } catch (e) {
      // treated as a failed call
    }
    if (!ok) noYouTube()
  }
  bridge.call(
    'luna://com.webos.applicationManager/launch',
    JSON.stringify({ id: 'youtube.leanback.v4', params: { contentTarget: `https://www.youtube.com/tv?v=${id}` } }),
  )
}
// Samsung hands an app a deep link as PAYLOAD. YouTube's id is the same on every Samsung TV.
const samsungTrailer = (id) => {
  try {
    const { application, ApplicationControl, ApplicationControlData } = window.tizen
    const data = [new ApplicationControlData('PAYLOAD', [JSON.stringify({ values: `v=${id}` })])]
    const view = new ApplicationControl('http://tizen.org/appcontrol/operation/view', null, null, null, data)
    application.launchAppControl(view, '111299001912', () => {}, noYouTube)
  } catch (e) {
    noYouTube()
  }
}

const onSport = (on) => {
  if (on === sport) return
  sport = on
  layOut()
  holdScreensaver('hixflix', on)
  keepScreenOn(on).catch(() => {})
}

// What a phone asks for. An empty channel stops the one that's on.
export const channel = async (id) => {
  const mine = ++sportTurn
  if (!id) return stopSport()
  turn++
  wake()
  await Promise.resolve(releasePlayer()).catch(() => {})
  if (mine !== sportTurn || !getStore().authenticated) return
  if (router.state.path !== '/home') {
    goHome()
    // The player lets go of the TV's video hardware as its page closes.
    await new Promise((resolve) => setTimeout(resolve, 1000))
  }
  if (mine === sportTurn) say({ do: 'channel', id })
}
// True when there was one to stop.
export const stopSport = () => {
  const was = sport
  say({ do: 'stop' })
  onSport(false)
  return was
}
// A phone's Play on TV opens the player over whatever Home was doing.
export const beforePhonePlay = () => {
  turn++
  sportTurn++
  played = true
  stopSport()
}

// Keys that reach the app while the page shows belong to the page.
export const forwardKey = (e) => {
  if (!visible) return false
  say({ do: 'key', code: e.keyCode })
  if (frame.contentWindow && !e.fromRemote) frame.contentWindow.focus()
  return true
}

const onMessage = async (e) => {
  const m = e.data
  if (!frame || e.source !== frame.contentWindow || e.origin !== new URL(HIXFLIX_URL).origin || !m || m.hixflix !== 1) return
  switch (m.do) {
    case 'server':
      if (typeof m.url === 'string' && /^https?:\/\//.test(m.url)) {
        server = m.url
        servers.splice(0).forEach((done) => done(server))
      }
      return
    case 'signIn':
    case 'signOut':
      asksToSignIn = true
      name = ''
      if (getStore().authenticated) say({ do: 'start' })
      return
    case 'approve': {
      let ok = false
      if (/^\d{6}$/.test(m.code) && getStore().authenticated) ok = await api.authorizeQuickConnect(m.code).then(() => true, () => false)
      return say({ do: 'approved', ok })
    }
    case 'me':
      asksToSignIn = false
      name = String(m.name || '')
      if (getStore().authenticated) sameUser()
      return
    case 'here':
      clearTimeout(slow)
      setState('here')
      return draw()
    case 'active':
      return void wake()
    case 'play':
      return play(String(m.id))
    case 'never mind':
      turn++
      return
    case 'sport':
      return onSport(m.on === true)
    case 'trailer':
      return trailer(String(m.url))
    case 'classic':
      return void router.to('/settings')
    case 'exit':
      return requestExit()
  }
}

export const start = () => {
  window.addEventListener('message', onMessage)
  setInterval(() => getStore().authenticated && !document.hidden && api.getCurrentUser().catch(() => {}), HELLO_MS)
  open()
}

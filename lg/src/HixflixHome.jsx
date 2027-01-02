// HixFlix for LG and Samsung TVs. Added to Moonfin on 2027-01-02. MPL-2.0, like the rest of Moonfin for Smart TVs.
// What's behind the HixFlix page on Home: a spinner until it's there, or what to do when it isn't coming.
import { Show, onMount } from 'solid-js'
import Ring from '../ui/components/Ring.jsx'
import { router } from '../app/router.js'
import { markHomeReady } from '../utils/homeReady.js'
import { open, pageState } from './host.js'

export default function HixflixHome() {
  onMount(markHomeReady)
  const line = (y, size, text, color) => (
    <text x={0} y={y} width={1920} maxWidth={1920} contain="width" textAlign="center" fontSize={size} color={color || '#ffffffff'}>
      {text}
    </text>
  )
  return (
    <view
      width={1920}
      height={1080}
      color="#0B0E14ff"
      onEnter={() => {
        if (pageState() === 'lost') open()
        return true
      }}
      onDown={() => {
        if (pageState() === 'lost') router.to('/classic')
        return true
      }}
    >
      <view x={960 - 295} y={360} width={590} height={133} src="resources/logo-and-text.webp" />
      <Show when={pageState() === 'opening'}>
        <Ring x={937} y={600} size={46} tint="#FFB020ff" />
      </Show>
      <Show when={pageState() === 'lost'}>
        <view>
          {line(580, 40, "Can't reach HixFlix right now.")}
          {line(650, 30, 'Press OK to try again, or Down for the backup view.', '#9AA3B2ff')}
        </view>
      </Show>
    </view>
  )
}

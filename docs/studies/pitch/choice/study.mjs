import {scenes, source, deal} from './deals.mjs'
import {face} from '../../../../web/games/pitch-deck.js'

const $ = id => document.getElementById(id)
const groups = {
  'The table': {rim:'Shade & edge', now:'Previous glow', plain:'Just the turn marker'},
  'From the counting study': {shade:'Shade alone', reach:'Shade & slide', lift:'Slide alone'},
  'Other ways to show a choice': {
    offer:'Stronger blue edge', space:'Separate cards', fan:'Open the fan',
    tabs:'Pick-up tabs', edge:'Full outline', spot:'Spotlight',
  },
}
const styles = Object.assign({}, ...Object.values(groups))
const nodes = [...document.querySelectorAll('iframe')]
const boards = () => nodes.map(node => node.contentWindow.board)
const other = frame => nodes.find(el => el !== frame).contentWindow.board
const checks = ['blind','mono','faces','left']
const params = new URLSearchParams(location.search)
const six = [{suit:'diamonds',rank:'jack'},{joker:'high'},
  ...['ten','nine','four','two'].map(rank => ({suit:'hearts',rank}))]
for (const hand of document.querySelectorAll('.sequence span')) {
  hand.innerHTML = six.map(card => '<i>' + face({face:card}) + '</i>').join('')
}
for (const key of checks) if (params.has(key)) $(key).checked = params.get(key) !== '0'
for (const [id, scene] of Object.entries(scenes)) $('scene').add(new Option(scene.title,id))
for (const [group, choices] of Object.entries(groups)) {
  const section = document.createElement('optgroup')
  section.label = group
  for (const [id, label] of Object.entries(choices)) section.append(new Option(label,id))
  $('style').append(section)
  $('compare').append(section.cloneNode(true))
}
const single = $('table').classList
single.toggle('single',params.has('single'))
let game, beat, timer, ready = false

function report(error) {
  const alert = document.querySelector('[role=alert]')
  alert.hidden = false
  alert.textContent = 'Couldn’t open this hand. ' + error.message
}
function save() {
  const q = new URLSearchParams()
  if (single.contains('single')) q.set('single',1)
  for (const id of checks) if ($(id).checked !== $(id).defaultChecked) q.set(id,Number($(id).checked))
  const hash = ['scene','style','compare'].map(id => $(id).value).join('/') + (beat === 'before' ? '/before' : '')
  history.replaceState(null, '', location.pathname + (q.size ? '?' + q : '') + '#' + hash)
}
function configure() {
  const settings = Object.fromEntries(checks.map(key => [key,$(key).checked]))
  $('layout').textContent = single.contains('single') ? 'Two tables' : 'One table'
  $('baseline').textContent = '⇄ ' + styles[$('compare').value]
  if (!ready) return
  boards().forEach((board,i) => {
    const style = $(i ? 'style' : 'compare').value
    board.options({...settings,style})
    nodes[i].title = 'Pitch · ' + styles[style]
  })
  save()
}
function controls() {
  const key = $('scene').value
  const v = game.view
  const end = v.phase === 'hand_summary' || v.finished
  $('before').setAttribute('aria-pressed',beat === 'before')
  const busy = boards().some(board => board.busy)
  $('here').setAttribute('aria-pressed',beat === 'here' && !busy)
  $('here').textContent = key === 'call' ? 'Your call' : key === 'kitty' ? 'Your look'
    : ['eight','pickup','found'].includes(key) ? 'Your lead' : 'Your play'
  const active = v.active_seats[0] === 'You' ? 'Sam' : v.active_seats[0]
  $('next').textContent = end ? 'Restart' : (active || 'Next') + ' →'
  $('next').hidden = !end && game.mine
  $('next').disabled = busy
}
function paint(reset = false, initial = null) {
  boards().forEach(board => board.show(game.view, reset, initial))
  controls()
  save()
}
function stopReplay() {
  clearTimeout(timer)
  $('watch').classList.remove('replaying')
  $('watch').querySelector('span').textContent = 'Replay'
  $('watch').setAttribute('aria-label','Replay the handoff')
  timer = null
}
function start(before = false) {
  stopReplay()
  if (!ready) return
  const key = $('scene').value
  beat = before ? 'before' : 'here'
  game.start(key,before)
  let initial = null
  if (key === 'call') initial = {suit:'hearts', rank:before ? null : 'jack'}
  if (['eight','pickup','found'].includes(key) && before) initial = {suit:scenes[key].suit ?? 'hearts', rank:'jack'}
  paint(true,initial)
}
function submit(action) {
  stopReplay()
  if (action.action === 'next_hand') return start()
  game.submit(action)
  beat = beat === 'before' && ['eight','pickup','found'].includes($('scene').value) ? 'here' : 'after'
  paint()
}
function next() {
  stopReplay()
  if (beat === 'before' && $('scene').value === 'call') return start()
  if (game.view.phase === 'hand_summary' || game.view.finished) return start()
  game.step()
  beat = beat === 'before' ? 'here' : 'after'
  paint()
}
function load(hash = location.hash) {
  const [key,style,compare,when] = hash.slice(1).split('/')
  $('scene').value = Object.hasOwn(scenes,key) ? key : 'eight'
  $('style').value = Object.hasOwn(styles,style) ? style : 'rim'
  $('compare').value = Object.hasOwn(styles,compare) ? compare : 'now'
  configure()
  start(when === 'before')
  if (key === 'six' && when === 'ten' || key === 'pickup' && when === 'jack') {
    const picked = game.view.state.your_hand.find(card => card.face.rank === when)
    boards().forEach(board => board.pick(String(picked.id)))
  }
  $(key === 'findings' ? 'findings' : 'table').scrollIntoView()
}
$('options').onclick = () => document.querySelector('dialog').showModal()
$('baseline').onclick = () => {
  const other = $('compare').value
  $('compare').value = $('style').value
  $('style').value = other
  configure()
}
$('layout').onclick = () => {single.toggle('single'); configure()}
for (const id of ['compare','style']) $(id).onchange = () => {
  const peer = $(id === 'compare' ? 'style' : 'compare')
  if (peer.value === $(id).value) peer.value = peer.value === 'now' ? 'rim' : 'now'
  configure()
}
$('scene').onchange = () => start()
$('before').onclick = () => start(true)
$('here').onclick = () => beat === 'before' && !game.mine ? next() : start()
$('next').onclick = next
$('watch').onclick = () => {
  if (timer) return stopReplay()
  start(true)
  $('watch').classList.add('replaying')
  $('watch').querySelector('span').textContent = 'Pause'
  $('watch').setAttribute('aria-label','Pause the replay')
  timer = setTimeout(next,2000)
}
for (const key of checks) $(key).onchange = configure
document.addEventListener('click', e => {
  const a = e.target.closest('a[href^="#"]')
  if (!a || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return
  e.preventDefault()
  const destination = $(a.hash.slice(1))
  if (destination) destination.scrollIntoView()
  else load(a.hash)
})
window.addEventListener('hashchange',() => load())
const framesReady = nodes.map(frame => new Promise(resolve => {
  frame.addEventListener('ready',resolve,{once:true})
  frame.addEventListener('act',e => submit(e.detail))
  frame.addEventListener('pick',e => {stopReplay(); other(frame).pick(e.detail)})
  frame.addEventListener('match',e => {stopReplay(); other(frame).match(e.detail)})
  frame.src = 'table.html'
}))
try {
  game = await deal(await (await fetch(source)).arrayBuffer())
  await Promise.all(framesReady)
  ready = true
  load()
  const observe = new MutationObserver(controls)
  for (const node of nodes) observe.observe(node.contentDocument.body,{subtree:true,attributes:true,attributeFilter:['inert','class']})
} catch (error) { report(error) }

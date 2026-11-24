// Runs the Disco module against real Disco API responses (recorded in test/fixtures from
// Disco's own router), with a stand-in for Companion. Usage: node test/run.js
const Module = require('module')
const path = require('path')
const fs = require('fs')

// Route the module's require('@companion-module/base') to the stand-in.
const mockPath = path.join(__dirname, 'mock-base.js')
const resolve = Module._resolveFilename
Module._resolveFilename = function (request, ...rest) {
	return request === '@companion-module/base' ? mockPath : resolve.call(this, request, ...rest)
}

const fixtures = path.join(__dirname, 'fixtures')
const read = (name) => JSON.parse(fs.readFileSync(path.join(fixtures, name), 'utf8'))
let status = read('status.json')
let sounds = read('sounds.json')
const layout = read('layout.json')

// Fake network: serves the fixtures and records every request.
let requests = []
let offline = false
global.fetch = async (url) => {
	const u = new URL(url)
	const target = u.pathname + u.search
	requests.push({ host: u.host, target })
	if (offline) throw Object.assign(new TypeError('fetch failed'), { cause: { code: 'ECONNREFUSED' } })
	const respond = (body, code = 200) => ({
		ok: code < 400,
		status: code,
		json: async () => body,
		arrayBuffer: async () => body,
	})
	if (u.pathname === '/api/status') return respond(structuredClone(status))
	if (u.pathname === '/api/sounds') return respond(structuredClone(sounds))
	if (u.pathname === '/api/layout') return respond(layout)
	const icon = /^\/api\/sounds\/([^/]+)\/icon\.png$/.exec(u.pathname)
	if (icon) {
		const sound = sounds.sounds.find((s) => s.id === icon[1])
		const file = sound && path.join(fixtures, `icon-${sound.name.replace(/ /g, '-')}-${u.searchParams.get('color')}.png`)
		if (!file || !fs.existsSync(file)) return respond({ ok: false, error: 'no icon' }, 404)
		const data = fs.readFileSync(file)
		return respond(data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength))
	}
	return respond({ ok: true })
}

let failures = 0
function check(ok, message) {
	console.log(ok ? `  ✓ ${message}` : `  ✗ ${message}`)
	if (!ok) failures++
}

const settle = async (instance) => {
	for (let i = 0; i < 200; i++) {
		await new Promise((r) => setTimeout(r, 5))
		if (!instance.polling) return
	}
}
const ctx = { parseVariablesInString: async (text) => String(text).replace('$(internal:pad)', '3') }
const actionRequest = async (instance, actionId, options) => {
	requests = []
	await instance.actions[actionId].callback({ actionId, options }, ctx)
	return requests.map((r) => r.target).find((t) => !t.startsWith('/api/status') && !t.startsWith('/api/sounds?'))
}

;(async () => {
	require('../src/main.js')
	const { getEntrypoint } = require('./mock-base.js')
	const { keyVariableName, formatRemaining } = require('../src/state.js')
	const { resolveAddress } = require('../src/config.js')
	const { instanceClass, upgradeScripts } = getEntrypoint()
	const byName = (name) => sounds.sounds.find((s) => s.name === name)

	console.log('Entry point')
	check(typeof instanceClass === 'function' && Array.isArray(upgradeScripts), 'the module registers its instance class with Companion')

	console.log('Connecting')
	const disco = new instanceClass({})
	await disco.init({ bonjourHost: null, host: '10.0.0.5', port: 34726, pollInterval: 5000 })
	await settle(disco)
	check(disco.recorded.status.at(-1)?.[0] === 'ok', 'connects and reports OK')
	check(requests.every((r) => r.host === '10.0.0.5:34726'), 'talks to the configured address')
	check(['/api/status', '/api/sounds', '/api/layout'].every((p) => requests.some((r) => r.target === p)), 'reads status, buttons and the key layout')
	const iconRequests = requests.filter((r) => r.target.includes('/icon.png'))
	check(iconRequests.length === 4, 'fetches icons (light, plus dark for dark-text colours)')
	check(iconRequests.every((r) => /size=72&color=[0-9A-F]{6}&layout=top$/.test(r.target)), 'icons come key-sized, drawn in the top half (layout=top)')

	console.log('Actions')
	const actionIds = Object.keys(disco.actions)
	check(
		['button', 'pad', 'key', 'name', 'stop_all', 'volume_set', 'volume_adjust', 'profile_load', 'profile_step'].every((id) => actionIds.includes(id)),
		`defines ${actionIds.length} actions`
	)
	const buttonChoices = disco.actions.button.options[0].choices
	check(buttonChoices.length === 5 && buttonChoices[0].label === 'Pad 1 · Q key — Applause', 'button list reads like Disco (“Pad 1 · Q key — Applause”)')
	check(disco.actions.key.options[0].choices.length > 90, 'key list offers every Disco key')
	check(disco.actions.profile_load.options[0].choices.map((c) => c.id).join('|') === 'Sunday Service|Youth Night', 'profile list matches Disco')
	const applause = byName('Applause')
	check((await actionRequest(disco, 'button', { button: applause.id, action: 'trigger', fade: '' })) === `/api/sounds/${applause.id}/trigger`, 'Play a button → trigger by id')
	check((await actionRequest(disco, 'button', { button: applause.id, action: 'stop', fade: '2.5' })) === `/api/sounds/${applause.id}/stop?fade=2.5`, '…stop with a custom fade')
	check((await actionRequest(disco, 'button', { button: applause.id, action: 'play', fade: '9' })) === `/api/sounds/${applause.id}/play`, '…the fade only applies to Stop')
	check((await actionRequest(disco, 'pad', { pad: '$(internal:pad)', action: 'toggle' })) === '/api/pads/3/toggle', 'Play a pad (with a variable) → /api/pads/3/toggle')
	const tone = byName('tone')
	check((await actionRequest(disco, 'key', { key: 'Num /', action: 'trigger' })) === `/api/sounds/${tone.id}/trigger`, 'a key with a slash (Num /) still works')
	check((await actionRequest(disco, 'name', { name: 'sad TROMBONE', action: 'stop', fade: '0' })) === `/api/sounds/${byName('Sad Trombone').id}/stop?fade=0`, 'by name ignores case')
	check((await actionRequest(disco, 'name', { name: 'AC/DC', action: 'trigger' })) === undefined && disco.recorded.logs.at(-1)?.[0] === 'warn', 'an unknown name with a slash is reported, not sent')
	check((await actionRequest(disco, 'stop_all', { fadeMode: 'disco', fade: 2 })) === '/api/stop-all', 'Stop all with Disco’s fade')
	check((await actionRequest(disco, 'stop_all', { fadeMode: 'custom', fade: 3 })) === '/api/stop-all?fade=3', 'Stop all with a custom fade')
	check((await actionRequest(disco, 'stop_all', { fadeMode: 'cut', fade: 3 })) === '/api/stop-all?fade=0', 'Cut all')
	check((await actionRequest(disco, 'volume_set', { volume: 80 })) === '/api/volume/80', 'set volume')
	check((await actionRequest(disco, 'volume_adjust', { direction: 'down', step: 10 })) === '/api/volume/down/10', 'volume down 10')
	check((await actionRequest(disco, 'profile_load', { profile: 'Youth Night' })) === '/api/profiles/Youth%20Night/load', 'open a profile by name')
	check((await actionRequest(disco, 'profile_step', { direction: 'previous' })) === '/api/profiles/previous', 'previous profile')
	await settle(disco)

	console.log('Variables')
	const variableIds = disco.variableDefinitions.map((v) => v.variableId)
	check(variableIds.includes('pad_32_name') && !variableIds.includes('pad_33_name'), 'one set of pad variables per grid cell (8 × 4)')
	check(['key_q_name', 'key_slash_name', 'key_num_slash_name', 'key_space_remaining'].every((id) => variableIds.includes(id)), 'key variables with safe names (q, slash, num_slash, space)')
	const values = disco.recorded.values
	check(values.pad_1_name === 'Applause' && values.pad_1_key === 'Q' && values.pad_3_name === 'Sad Trombone' && values.pad_9_name === '', 'pad names and keys')
	check(values.key_num_slash_name === 'tone', 'keyboard-only button on Num /')
	check(values.profile === 'Sunday Service' && values.profile_number === 1 && values.profile_count === 2 && values.volume === 100 && values.connected === true, 'profile, volume, connected')

	console.log('Presets')
	const presetIds = Object.keys(disco.presets)
	check(['pad_1', 'pad_2', 'pad_3', 'pad_4'].every((id) => presetIds.includes(id)), 'a preset for each pad with a sound')
	check(['key_q', 'key_slash', 'key_space', 'key_num_slash'].every((id) => presetIds.includes(id)), 'a preset for each key with a sound')
	check(['stop_all', 'cut_all', 'now_playing', 'volume_up', 'volume_down', 'status', 'profile_1', 'profile_2', 'profile_next', 'profile_previous', 'profile_current'].every((id) => presetIds.includes(id)), 'control and profile presets')
	check(disco.presets.pad_1.feedbacks[0].feedbackId === 'pad_look' && disco.presets.pad_1.steps[0].down[0].actionId === 'pad', 'pad presets play their pad and look like Disco')
	check(!!disco.presets.pad_1.previewStyle?.png64 && !disco.presets.pad_4.previewStyle?.png64, 'previews show icons where buttons have them')
	check(disco.presets.volume_up.style.text.includes('$(disco:volume)'), 'presets use this connection’s variables')
	const allFeedbackIds = Object.keys(disco.feedbacks)
	const actionsUsed = Object.values(disco.presets).flatMap((p) => p.steps.flatMap((s) => s.down.map((a) => a.actionId)))
	const feedbacksUsed = Object.values(disco.presets).flatMap((p) => p.feedbacks.map((f) => f.feedbackId))
	check(actionsUsed.every((id) => actionIds.includes(id)) && feedbacksUsed.every((id) => allFeedbackIds.includes(id)), 'every preset uses real actions and feedbacks')
	check(
		Object.values(disco.presets).every((p) => p.feedbacks.every((f) => disco.feedbacks[f.feedbackId].type === 'advanced' || f.style)),
		'boolean feedbacks in presets carry a style'
	)

	console.log('Feedbacks while idle')
	const look = (pad) => disco.feedbacks.pad_look.callback({ options: { pad, icon: true, time: true, dim: true } }, ctx)
	const idle = look(1)
	check(idle.text === 'Applause' && idle.png64 && idle.alignment === 'center:bottom' && idle.size === 14, 'pad 1: icon at the top, name underneath at size 14')
	check(idle.bgcolor === ((107 << 16) | (37 << 8) | 73), 'not playing: Disco pink, dimmed')
	check(Object.keys(look(9)).length === 0, 'an empty pad leaves the key’s own text alone')
	check(disco.feedbacks.anything_playing.callback({ options: {} }) === false, 'nothing playing')
	check(disco.feedbacks.connected.callback({ options: {} }) === true && disco.feedbacks.disconnected.callback({ options: {} }) === false, '“Disco is online” while connected')
	const statusFeedbacks = disco.presets.status.feedbacks
	check(
		statusFeedbacks[0].feedbackId === 'connected' && statusFeedbacks[0].style.text === 'DISCO\nONLINE' && statusFeedbacks[0].style.bgcolor === ((46 << 16) | (160 << 8) | 67) &&
			statusFeedbacks[1].feedbackId === 'disconnected' && statusFeedbacks[1].style.text === 'DISCO\nOFFLINE',
		'connection preset: green DISCO ONLINE, red DISCO OFFLINE'
	)
	check(disco.feedbacks.profile_active.callback({ options: { profile: 'sunday service' } }) === true, 'open profile matched (ignoring case)')
	check(disco.feedbacks.key_look.callback({ options: { key: 'space', icon: true, time: true, dim: false } }).text === 'Countdown', 'key look by key name (any case)')

	console.log('While playing')
	const trombone = byName('Sad Trombone')
	status = {
		...status,
		playing: [
			{ ...applause, playing: true, elapsed: 1.2, remaining: 0.8 },
			{ ...trombone, playing: true, elapsed: 61.5, remaining: null },
		],
	}
	disco.recorded.checked = []
	await disco.poll()
	const lit = look(1)
	check(lit.bgcolor === ((237 << 16) | (82 << 8) | 163) && lit.text === 'Applause\n-0:01', 'pad 1 lights up full colour with the time left')
	const yellow = look(3)
	check(yellow.text === 'Sad Trombone\nLOOP' && yellow.color === ((20 << 16) | (18 << 8) | 24), 'a looping yellow pad shows LOOP in dark text')
	check(yellow.png64 && yellow.png64 !== look(1).png64, '…with its dark icon')
	check(yellow.size < 14, `…in smaller text so three lines fit under the icon (size ${yellow.size})`)
	check(values.now_playing === 'Sad Trombone, Applause' && values.now_playing_last === 'Sad Trombone' && values.now_playing_remaining === 'LOOP' && values.now_playing_elapsed === '1:01', 'now-playing variables (newest first)')
	check(values.pad_1_playing === true && values.pad_1_remaining === '-0:01' && values.key_q_playing === true && values.playing_count === 2, 'per-pad and per-key playing variables')
	check(disco.recorded.checked.some((ids) => ids.includes('pad_look') && ids.includes('anything_playing')), 'playback feedbacks are re-checked')
	check(disco.feedbacks.pad_playing.callback({ options: { pad: 1 } }) && !disco.feedbacks.pad_playing.callback({ options: { pad: 2 } }), 'Pad is playing')
	disco.recorded.checked = []
	await disco.poll()
	check(disco.recorded.checked.length === 0, 'nothing re-checked when nothing changed')

	console.log('Changes made in Disco')
	const renamed = structuredClone(sounds)
	renamed.sounds[0].name = 'Big Applause'
	sounds = renamed
	status = { ...status, revision: status.revision + 1, playing: [], profile: 'Youth Night', profiles: ['Sunday Service', 'Youth Night', 'Christmas'] }
	const before = disco.recorded.definitionUpdates
	await disco.poll()
	check(disco.recorded.definitionUpdates > before && disco.actions.button.options[0].choices[0].label.endsWith('Big Applause'), 'a renamed button updates the dropdowns')
	check(values.pad_1_name === 'Big Applause' && values.profile === 'Youth Night' && values.profile_count === 3, 'variables follow (name, profile)')
	check(Object.keys(disco.presets).includes('profile_3'), 'a new profile gets a preset')
	check(disco.feedbacks.profile_active.callback({ options: { profile: 'Youth Night' } }) === true, 'Profile is open follows the switch')

	console.log('Losing and regaining Disco')
	offline = true
	await disco.poll()
	const failure = disco.recorded.status.at(-1)
	check(failure[0] === 'connection_failure' && /Nothing is listening/.test(failure[1]), `reports: “${failure[1]}”`)
	check(disco.feedbacks.disconnected.callback({ options: {} }) === true && values.connected === false, '“Disco is offline” feedback and variable')
	check(disco.feedbacks.connected.callback({ options: {} }) === false, '…and “Disco is online” turns off')
	const statusCount = disco.recorded.status.length
	await disco.poll()
	check(disco.recorded.status.length === statusCount, 'doesn’t repeat the error every poll')
	offline = false
	requests = []
	await disco.poll()
	check(disco.recorded.status.at(-1)[0] === 'ok' && requests.some((r) => r.target === '/api/sounds'), 'reconnects and re-reads the buttons')
	check(disco.feedbacks.connected.callback({ options: {} }) === true && disco.recorded.checked.at(-1)?.length === 0, '…and re-checks every feedback (back to green)')

	console.log('Settings')
	check(resolveAddress({ bonjourHost: '10.0.0.9:4000', host: 'ignored', port: 1 }).host === '10.0.0.9' && resolveAddress({ bonjourHost: '10.0.0.9:4000' }).port === 4000, 'a Mac found on the network (Bonjour) wins')
	check(resolveAddress({ bonjourHost: null, host: ' 127.0.0.1 ', port: 34726 }).host === '127.0.0.1', 'manual address')
	await disco.configUpdated({ bonjourHost: null, host: '', port: 34726, pollInterval: 5000 })
	check(disco.recorded.status.at(-1)[0] === 'bad_config', 'no address → asks for one')
	check(disco.getConfigFields().some((f) => f.type === 'bonjour-device' && f.id === 'bonjourHost'), 'config offers Disco Macs found on the network')

	console.log('Helpers')
	check(keyVariableName('Num /') === 'num_slash' && keyVariableName('Page Up') === 'page_up' && keyVariableName('`') === 'grave' && keyVariableName('F1') === 'f1', 'key names become variable names')
	check(formatRemaining(7.2) === '-0:08' && formatRemaining(65) === '-1:05' && formatRemaining(null) === 'LOOP' && formatRemaining(undefined) === '', 'time left formatting')
	const { textSizeUnderIcon } = require('../src/state.js')
	check(textSizeUnderIcon('Applause') === 14 && textSizeUnderIcon('Applause\n-0:01') === 14, 'short names stay at size 14 under an icon')
	check(textSizeUnderIcon('Walk-in Music\n-1:20') < 14 && textSizeUnderIcon('Countdown to Service Start\n-4:59') >= 9, 'longer names shrink to fit (never below 9)')

	await disco.destroy()
	console.log(failures === 0 ? '\nAll module checks passed.' : `\n${failures} check(s) failed.`)
	process.exit(failures === 0 ? 0 : 1)
})().catch((error) => {
	console.error(error)
	process.exit(1)
})

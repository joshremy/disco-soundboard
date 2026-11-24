const { soundByPad, padCount, keyVariableName, formatRemaining, formatElapsed } = require('./state')

/** Sounds on keys, keyed by their variable name ("q", "f1", "num_slash"). */
function keyedSounds(state) {
	const byName = new Map()
	for (const sound of state.sounds) if (sound.key) byName.set(keyVariableName(sound.key), sound)
	return byName
}

function getVariableDefinitions(state) {
	const definitions = [
		{ variableId: 'connected', name: 'Connected to Disco (true / false)' },
		{ variableId: 'profile', name: 'Open profile' },
		{ variableId: 'profile_number', name: 'Open profile’s number (1 = first in the list)' },
		{ variableId: 'profile_count', name: 'Number of profiles' },
		{ variableId: 'volume', name: 'Master volume (%)' },
		{ variableId: 'playing_count', name: 'How many sounds are playing' },
		{ variableId: 'now_playing', name: 'Names of everything playing (newest first)' },
		{ variableId: 'now_playing_last', name: 'The sound started most recently (still playing)' },
		{ variableId: 'now_playing_remaining', name: 'Time left of that sound (-0:07, or LOOP)' },
		{ variableId: 'now_playing_elapsed', name: 'Time played of that sound (0:12)' },
	]
	for (let n = 1; n <= padCount(state); n++) {
		definitions.push(
			{ variableId: `pad_${n}_name`, name: `Pad ${n}: name` },
			{ variableId: `pad_${n}_key`, name: `Pad ${n}: keyboard key` },
			{ variableId: `pad_${n}_playing`, name: `Pad ${n}: playing (true / false)` },
			{ variableId: `pad_${n}_remaining`, name: `Pad ${n}: time left while playing` }
		)
	}
	for (const [id, sound] of keyedSounds(state)) {
		definitions.push(
			{ variableId: `key_${id}_name`, name: `${sound.key} key: name` },
			{ variableId: `key_${id}_playing`, name: `${sound.key} key: playing (true / false)` },
			{ variableId: `key_${id}_remaining`, name: `${sound.key} key: time left while playing` }
		)
	}
	return definitions
}

function getVariableValues(state) {
	const values = {
		connected: state.connected,
		profile: state.activeProfile,
		profile_number: state.profiles.indexOf(state.activeProfile) + 1 || '',
		profile_count: state.profiles.length,
		volume: state.volume,
		playing_count: state.playing.size,
	}
	const newestFirst = [...state.playingOrder].reverse().filter((id) => state.playing.has(id))
	values.now_playing = newestFirst.map((id) => state.playing.get(id).name).join(', ')
	const last = newestFirst.length ? state.playing.get(newestFirst[0]) : null
	values.now_playing_last = last ? last.name : ''
	values.now_playing_remaining = last ? formatRemaining(last.remaining) : ''
	values.now_playing_elapsed = last ? formatElapsed(last.elapsed) : ''

	const describe = (prefix, sound) => {
		const playing = sound ? state.playing.get(sound.id) : null
		values[`${prefix}_name`] = sound ? sound.name : ''
		values[`${prefix}_playing`] = !!playing
		values[`${prefix}_remaining`] = playing ? formatRemaining(playing.remaining) : ''
	}
	for (let n = 1; n <= padCount(state); n++) {
		const sound = soundByPad(state, n)
		describe(`pad_${n}`, sound)
		values[`pad_${n}_key`] = sound?.key ?? ''
	}
	for (const [id, sound] of keyedSounds(state)) describe(`key_${id}`, sound)
	return values
}

module.exports = { getVariableDefinitions, getVariableValues }

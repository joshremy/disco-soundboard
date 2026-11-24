const { InstanceBase, InstanceStatus, runEntrypoint } = require('@companion-module/base')
const UpgradeScripts = require('./upgrades')
const { getConfigFields, resolveAddress } = require('./config')
const { DiscoClient } = require('./api')
const { emptyState } = require('./state')
const { getActionDefinitions } = require('./actions')
const { getFeedbackDefinitions, PLAYBACK_FEEDBACKS } = require('./feedbacks')
const { getVariableDefinitions, getVariableValues } = require('./variables')
const { getPresetDefinitions } = require('./presets')

// Icons come as key-sized images with the icon in the top part and the bottom left clear
// for the name: Companion stretches a button's image to fill the key, so the placement has
// to be in the image itself.
const ICON_SIZE = 72
const ICON_INK = { light: 'FFFFFF', dark: '141218' }

/**
 * Companion connection to Disco. Polls GET /api/status (what's playing, the open profile,
 * volume, and a revision number that changes whenever buttons change); when the revision
 * changes it re-reads the buttons and refreshes dropdowns, variables and presets.
 */
class DiscoInstance extends InstanceBase {
	constructor(internal) {
		super(internal)
		this.state = emptyState()
		this.icons = new Map()
		this.client = null
		this.timer = null
		this.polling = false
		this.failureReported = false
		this.lastValues = {}
		this.lastPlaybackSignature = ''
		this.definitionsKey = ''
	}

	async init(config) {
		this.config = config
		this.restart()
	}

	async destroy() {
		this.stopPolling()
		this.client = null
	}

	async configUpdated(config) {
		this.config = config
		this.restart()
	}

	getConfigFields() {
		return getConfigFields()
	}

	// MARK: Connection

	restart() {
		this.stopPolling()
		this.state = emptyState()
		this.icons.clear()
		this.lastValues = {}
		this.lastPlaybackSignature = ''
		this.failureReported = false
		this.client = null

		const address = resolveAddress(this.config)
		this.updateDefinitions(true)
		this.publish(true)
		if (!address) {
			this.updateStatus(InstanceStatus.BadConfig, 'Enter the address of the Mac running Disco')
			return
		}
		this.client = new DiscoClient(address.host, address.port)
		this.updateStatus(InstanceStatus.Connecting, `Looking for Disco at ${address.host}:${address.port}`)
		const interval = Math.min(5000, Math.max(100, Number(this.config?.pollInterval) || 250))
		this.timer = setInterval(() => this.poll(), interval)
		this.poll()
	}

	stopPolling() {
		if (this.timer) clearInterval(this.timer)
		this.timer = null
	}

	async poll() {
		const client = this.client
		if (!client || this.polling) return
		this.polling = true
		try {
			const status = await client.get('/api/status')
			if (client !== this.client) return // settings changed meanwhile
			const wasConnected = this.state.connected
			let boardChanged = false
			if (!wasConnected || status.revision !== this.state.revision) {
				await this.loadBoard(client)
				if (client !== this.client) return
				this.state.revision = status.revision
				boardChanged = true
			}
			this.state.connected = true
			const profilesChanged = this.applyStatus(status)
			if (!wasConnected) {
				this.failureReported = false
				this.updateStatus(InstanceStatus.Ok)
				this.log('info', `Connected to Disco ${status.version ?? ''}`.trim())
			}
			if (boardChanged || profilesChanged) this.updateDefinitions()
			this.publish(boardChanged || profilesChanged || !wasConnected)
		} catch (error) {
			if (client !== this.client) return
			const wasConnected = this.state.connected
			this.state.connected = false
			this.state.playing = new Map()
			this.state.playingOrder = []
			this.state.revision = null // read everything again when Disco is back
			if (wasConnected || !this.failureReported) {
				this.failureReported = true
				this.updateStatus(InstanceStatus.ConnectionFailure, describe(error))
				if (wasConnected) this.log('warn', `Lost connection to Disco: ${describe(error)}`)
				this.publish(true)
			}
		} finally {
			this.polling = false
		}
	}

	/** Reads the open profile's buttons (and, once, Disco's key names), plus their icons. */
	async loadBoard(client) {
		const board = await client.get('/api/sounds')
		this.state.sounds = Array.isArray(board.sounds) ? board.sounds : []
		this.state.gridColumns = Number(board.gridColumns) || 8
		this.state.gridRows = Number(board.gridRows) || 4
		if (!this.state.keys.length) {
			try {
				const layout = await client.get('/api/layout')
				this.state.keys = (layout.keys ?? []).filter((k) => k.assignable).map((k) => ({ name: k.name, code: k.code }))
			} catch {
				// Older Disco without /api/layout: key dropdowns list just the keys in use.
			}
		}
		await this.loadIcons(client)
	}

	/** Fetches each button's icon (cached by button, icon and ink colour). */
	async loadIcons(client) {
		const wanted = new Map()
		for (const sound of this.state.sounds) {
			if (!sound.icon) continue
			wanted.set(iconKey(sound, 'light'), { sound, variant: 'light' })
			if (String(sound.textColorHex).toUpperCase() !== '#FFFFFF') wanted.set(iconKey(sound, 'dark'), { sound, variant: 'dark' })
		}
		for (const key of [...this.icons.keys()]) if (!wanted.has(key)) this.icons.delete(key)
		for (const [key, { sound, variant }] of wanted) {
			if (this.icons.has(key)) continue
			try {
				this.icons.set(key, await client.getBase64(`/api/sounds/${sound.id}/icon.png?size=${ICON_SIZE}&color=${ICON_INK[variant]}&layout=top`))
			} catch {
				// Leave it out; the button still shows its name and colour.
			}
		}
	}

	/** A button's icon as base64 PNG, if Disco has drawn one. */
	iconFor(sound, variant = 'light') {
		return this.icons.get(iconKey(sound, variant)) ?? this.icons.get(iconKey(sound, 'light')) ?? null
	}

	/** Takes in a status reply. Returns true if the list of profiles changed. */
	applyStatus(status) {
		const state = this.state
		state.volume = Number(status.volume) || 0
		const profiles = Array.isArray(status.profiles) ? status.profiles : status.profile ? [status.profile] : []
		const listChanged = profiles.join('\n') !== state.profiles.join('\n')
		state.profiles = profiles
		state.activeProfile = status.profile ?? ''
		state.playing = new Map()
		state.playingOrder = []
		for (const item of status.playing ?? []) {
			const remaining = 'remaining' in item ? (item.remaining === null ? null : Number(item.remaining)) : undefined
			state.playing.set(item.id, { name: item.name, elapsed: Number(item.elapsed) || 0, remaining })
			state.playingOrder.push(item.id)
		}
		return listChanged
	}

	// MARK: Companion definitions and updates

	/** Re-sends actions, feedbacks, variables and presets when the buttons or profiles change. */
	updateDefinitions(force = false) {
		const s = this.state
		const key = JSON.stringify([
			this.label,
			s.gridColumns,
			s.gridRows,
			s.profiles,
			s.keys.length,
			s.sounds.map((b) => [b.id, b.name, b.pad, b.key, b.colorHex, b.icon?.value, !!this.iconFor(b)]),
		])
		if (!force && key === this.definitionsKey) return
		this.definitionsKey = key
		this.setActionDefinitions(getActionDefinitions(this))
		this.setFeedbackDefinitions(getFeedbackDefinitions(this))
		this.setVariableDefinitions(getVariableDefinitions(this.state))
		this.setPresetDefinitions(getPresetDefinitions(this))
		this.lastValues = {}
	}

	/** Sends changed variable values and re-checks the feedbacks that may have changed. */
	publish(everything = false) {
		const values = getVariableValues(this.state)
		const changed = {}
		for (const [id, value] of Object.entries(values)) {
			if (everything || this.lastValues[id] !== value) changed[id] = value
		}
		if (Object.keys(changed).length) this.setVariableValues(changed)
		const profileChanged = this.lastValues.profile !== values.profile
		this.lastValues = values

		const signature = [...this.state.playing].map(([id, p]) => `${id}:${p.remaining == null ? 'x' : Math.ceil(p.remaining)}`).join(',')
		if (everything) {
			this.checkFeedbacks()
		} else {
			if (signature !== this.lastPlaybackSignature) this.checkFeedbacks(...PLAYBACK_FEEDBACKS)
			if (profileChanged) this.checkFeedbacks('profile_active')
		}
		this.lastPlaybackSignature = signature
	}

	/** Sends a command to Disco, then checks back right away so feedback is instant. */
	async request(path) {
		if (!this.client) return this.log('warn', 'Set up the connection to Disco first')
		try {
			await this.client.get(path)
		} catch (error) {
			this.log('warn', `Disco: ${describe(error)}`)
		}
		setTimeout(() => this.poll(), 30)
	}
}

function iconKey(sound, variant) {
	return `${sound.id}|${sound.icon?.type}:${sound.icon?.value}|${sound.textColorHex}|${variant}`
}

/** A readable reason for a failed request. */
function describe(error) {
	const code = error?.cause?.code
	if (error?.name === 'TimeoutError' || error?.name === 'AbortError') return 'Disco didn’t answer in time'
	if (code === 'ECONNREFUSED') return 'Nothing is listening — is Disco open, with remote control on?'
	if (code === 'EHOSTUNREACH' || code === 'ENETUNREACH' || code === 'EHOSTDOWN') return 'That Mac can’t be reached on the network'
	if (code === 'ENOTFOUND') return 'That address can’t be found'
	return error?.message || String(error)
}

runEntrypoint(DiscoInstance, UpgradeScripts)

module.exports = { DiscoInstance, describe }

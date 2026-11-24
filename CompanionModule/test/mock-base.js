// A stand-in for @companion-module/base, so the module can be tested without Companion.
// It records what the module sends to Companion (definitions, variables, status, logs).
// The InstanceStatus values, the Regex.HOSTNAME pattern and combineRgb mirror those in
// @companion-module/base 1.12.1 (MIT License — https://github.com/bitfocus/companion-module-base).
const InstanceStatus = {
	Ok: 'ok',
	Connecting: 'connecting',
	Disconnected: 'disconnected',
	ConnectionFailure: 'connection_failure',
	BadConfig: 'bad_config',
	UnknownError: 'unknown_error',
	UnknownWarning: 'unknown_warning',
}

const Regex = {
	HOSTNAME: '/^(([a-zA-Z0-9]|[a-zA-Z0-9][a-zA-Z0-9-]*[a-zA-Z0-9])\\.)*([A-Za-z0-9]|[A-Za-z0-9][A-Za-z0-9-]*[A-Za-z0-9])$/',
}

const combineRgb = (r, g, b) => ((r & 0xff) << 16) | ((g & 0xff) << 8) | (b & 0xff)

class InstanceBase {
	constructor() {
		this.label = 'disco'
		this.recorded = { status: [], logs: [], values: {}, checked: [], definitionUpdates: 0 }
	}
	setActionDefinitions(definitions) {
		this.actions = definitions
		this.recorded.definitionUpdates++
	}
	setFeedbackDefinitions(definitions) {
		this.feedbacks = definitions
	}
	setVariableDefinitions(definitions) {
		this.variableDefinitions = definitions
	}
	setVariableValues(values) {
		Object.assign(this.recorded.values, values)
	}
	setPresetDefinitions(presets) {
		this.presets = presets
	}
	checkFeedbacks(...ids) {
		this.recorded.checked.push(ids)
	}
	updateStatus(status, message) {
		this.recorded.status.push([status, message ?? null])
	}
	log(level, message) {
		this.recorded.logs.push([level, message])
	}
}

let entrypoint = null
function runEntrypoint(instanceClass, upgradeScripts) {
	entrypoint = { instanceClass, upgradeScripts }
}

module.exports = {
	InstanceBase,
	InstanceStatus,
	Regex,
	combineRgb,
	runEntrypoint,
	getEntrypoint: () => entrypoint,
}

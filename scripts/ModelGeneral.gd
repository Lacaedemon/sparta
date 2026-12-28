class_name ModelGeneral
extends Node
## Asks the player's own Claude Code for the enemy general's plan (ModelPlan), once, while the battle
## waits to begin. It asks first how Claude Code is signed in, and goes no further unless that is with the
## player's own subscription, never a pay-per-use key. Emits `planned` once, with the plan, or with {} and
## the reason there is none; the built-in general then fights as always.
## The model is given words and gives back words: it has no tools, and none of the player's own plugins,
## hooks or notes are loaded. Whatever comes back is held to ModelPlan.checked.

signal planned(plan: Dictionary, why_not: String)
# A subscriber's sign-in in `claude auth status`. A token of his reads as one that is paid by use does.
const SUBSCRIBER := "claude.ai"
const SIGN_IN := ["auth", "status", "--json"]
const ROLE := "You plan battles for a game about ancient armies."   # for Claude Code's own, which names folders
const PAID_KEYS := [   # these would make Claude Code use something other than the subscription
		"ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_PROFILE", "ANTHROPIC_BASE_URL",
		"CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY"]

var command: String = "claude"
var model: String = ""          # empty: the one the player has chosen in Claude Code
var patience_s: float = 120.0   # how long the battle waits for both answers together
var holds_the_battle: bool = false   # then the battle set going by any other hand is his sign to stop

var _run := CommandRun.new()
var _question: String = ""
var _asked_sign_in: bool = false
var _asked_at_ms: int = 0       # by the clock, since the game itself may run slowed
var _done: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # the battle stands still meanwhile


func ask(question: String) -> void:
	_question = question
	_asked_at_ms = Time.get_ticks_msec()
	_start(SIGN_IN)


## Stop waiting: the battle goes on under the built-in general.
func give_up(why: String) -> void:
	_end({}, why)


func _start(args: Array) -> void:
	var program: String = CommandRun.where(command)
	if program == "" or not _run.start(program, args, PAID_KEYS):   # nor will Windows start one that is not there
		give_up("Claude Code was not found on this computer, or could not be started")


func _process(_delta: float) -> void:
	if _done:
		return
	if Time.get_ticks_msec() - _asked_at_ms > patience_s * 1000.0:
		give_up("no plan came in time")
	elif holds_the_battle and not get_tree().paused:
		give_up("the battle began before his plan came")
	elif _run.finished():
		if _asked_sign_in:
			_read_plan(_run.output())
		else:
			_read_sign_in(_run.output())


func _read_sign_in(text: String) -> void:
	_asked_sign_in = true
	if text.strip_edges() == "":
		give_up("Claude Code did not say how it is signed in")
		return
	var said: Variant = ModelPlan.as_json(text)
	if not said is Dictionary or said.get("authMethod") != SUBSCRIBER or not said.get("subscriptionType"):
		give_up("Claude Code is not signed in with a Claude subscription")
		return
	var args: Array = ["-p", _question, "--system-prompt", ROLE, "--output-format", "json",
			"--tools", "", "--safe-mode", "--strict-mcp-config", "--no-session-persistence"]
	_start(args + (["--model", model] if model != "" else []))


func _read_plan(text: String) -> void:
	var said: Variant = ModelPlan.as_json(text)
	if said is Array and not said.is_empty():
		said = said.back()   # the player has it say everything it does; the result comes last
	if not said is Dictionary or said.get("is_error", true) or not said.get("result") is String:
		give_up("Claude Code gave no answer")
		return
	var plan: Dictionary = ModelPlan.read_from(said["result"])
	_end(plan, "" if not plan.is_empty() else "the answer was not a plan")


func _end(plan: Dictionary, why_not: String) -> void:
	if _done:
		return
	_done = true
	_run.stop()
	planned.emit(plan, why_not)


func _exit_tree() -> void:
	_run.stop()

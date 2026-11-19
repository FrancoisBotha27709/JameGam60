
class_name DialoguePresenter
extends Control
## The contract between a conversation and whatever shows it.
##
## Extend this, override the four present_* / close functions, emit the signals,
## and DialogueRunner can drive your UI. TalkingScreen is one implementation;
## a flight-time comms popup or subtitle bar would be another.

## Emit when the player asks to move past the current line.
signal advance_requested

## Emit with the index into the labels given to present_choices().
signal choice_picked(index : int)

## Emit when the current line is fully shown (typed out, animation done).
## Emitting immediately from present_line() is fine for presenters that don't animate.
signal line_finished

## Presentation lifecycle.
signal conversation_started
signal conversation_finished

## Line presentation lifecycle.
signal line_started

## Speaker voice lifecycle.
signal character_started_talking
signal character_stopped_talking
signal player_started_talking
signal player_stopped_talking

## Player interaction.
signal advanced


## Show one line. Required.
func present_line(_line : DialogueLine) -> void:
	pass


## Show selectable choices. Called after line_finished when the line has choices.
func present_choices(_labels : Array[String]) -> void:
	pass


## Show a short log message such as "new contact added". Optional.
func present_notice(_text : String) -> void:
	pass


## The conversation is over. Hide, clean up, notify the rest of the game.
func close() -> void:
	pass

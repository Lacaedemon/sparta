class_name Remembered
extends RefCounted
## Keeps the answers of a function that hangs on nothing but what it is asked. Where each man of a block
## has his place, who stands before him and behind him, and which rank he is in change only as the block
## is dealt anew, loses a man, or opens or closes its files or ranks. Yet they are asked for many times a
## tick. The same question always has the same answer, so nothing in a battle hangs on what is kept here.


## What `work_out` answers to `asked`, its arguments: from `known`, the caller's own store, where the same
## was asked before. The store starts afresh at `most` answers. What comes back is the store's own: a
## caller who writes to it, or hands it on to one who may, takes a duplicate.
static func answer(known: Dictionary, work_out: Callable, asked: Array, most: int = 512) -> Variant:
	var out: Variant = known.get(asked)
	if out == null:
		out = work_out.callv(asked)
		if known.size() >= most:
			known.clear()
		known[asked.duplicate(true)] = out   # apart from the arrays asked with, which go on changing
	return out

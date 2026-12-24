import Host

## Lines in the database's log, which `spacetime logs` shows.
Log := [].{
	error! : Str => {}
	error! = |message| Host.log!(0, message)

	warn! : Str => {}
	warn! = |message| Host.log!(1, message)

	info! : Str => {}
	info! = |message| Host.log!(2, message)

	debug! : Str => {}
	debug! = |message| Host.log!(3, message)
}

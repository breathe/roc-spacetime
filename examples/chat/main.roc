app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Database
import stdb.Identity
import stdb.Key
import stdb.Log
import stdb.Option
import stdb.Reducer
import stdb.Rows
import stdb.Table
import stdb.Tables
import stdb.Timestamp
import stdb.UniqueKey

# Who may be in the chat, and what they said: clients subscribe to both.

User : { identity : Identity, name : Option(Str), online : Bool }

Message : { id : U64, sender : Identity, sent : Timestamp, body : Body }

Body : { text : Str, tags : List(Str) }

users : Table(User)
users = Table.public("user").primary_key(|row| row.identity).unique(|row| row.name)

messages : Table(Message)
messages = Table.public("message").primary_key(|row| row.id).auto_inc(|row| row.id).index(|row| row.sender)

Db : {
	users : Rows(User),
	user_by_identity : UniqueKey(User, Identity),
	messages : Rows(Message),
	messages_by_sender : Key(Message, Identity),
}

Ctx : Reducer.Ctx(Db)

tables : Tables(Db)
tables = {
	users: users.rows(),
	user_by_identity: users.unique_key(|row| row.identity),
	messages: messages.rows(),
	messages_by_sender: messages.key(|row| row.sender),
}.Tables

database : Database
database = tables.reducers([
	Reducer.init(
		|_| {
			Log.info!("the chat is open")
			Ok({})
		},
	),
	Reducer.on_connect(|ctx| set_online!(ctx, True)),
	Reducer.on_disconnect(|ctx| set_online!(ctx, False)),
	Reducer.new("set_name", set_name!),
	Reducer.new("send", send!),
	Reducer.new("forget_me", forget_me!),
	Reducer.new("send_then_crash", send_then_crash!),
])

set_online! : Ctx, Bool => Try({}, Str)
set_online! = |ctx, online|
	match ctx.db.user_by_identity.find!(ctx.sender) {
		Ok(user) => replace!(ctx, { ..user, online })
		Err(NotFound) => {
			# A name of nobody is still a value no two rows may share, so a new user is called
			# by who they are until they say otherwise.
			name = Option.Some(ctx.sender.to_str())
			ctx.db.users.insert!({ identity: ctx.sender, name, online }).map_ok(|_| {}).map_err(|_| "you are here already")
		}
	}

set_name! : Ctx, { name : Str } => Try({}, Str)
set_name! = |ctx, { name }| {
	if name.is_empty() {
		return Err("a name has at least one letter")
	}
	match ctx.db.user_by_identity.find!(ctx.sender) {
		Ok(user) => replace!(ctx, { ..user, name: Option.Some(name) })
		Err(NotFound) => Err("connect before you take a name")
	}
}

replace! : Ctx, User => Try({}, Str)
replace! = |ctx, user|
	match ctx.db.user_by_identity.update!(user) {
		Ok({}) => Ok({})
		Err(AlreadyExists) => Err("that name is taken")
		Err(NotFound) => Err("you are not in the chat")
	}

send! : Ctx, { tags : List(Str), text : Str } => Try({}, Str)
send! = |ctx, { tags, text }| {
	if text.is_empty() {
		return Err("a message says something")
	}
	match ctx.db.messages.insert!({ id: 0, sender: ctx.sender, sent: ctx.at, body: { text, tags } }) {
		Ok(message) => {
			said = ctx.db.messages_by_sender.filter!(ctx.sender).len()
			Log.info!("message ${message.id.to_str()} has ${message.body.tags.len().to_str()} tags; ${said.to_str()} by its sender, ${ctx.db.messages.count!().to_str()} in all")
			Ok({})
		}
		Err(AlreadyExists) => Err("the message is there already")
	}
}

forget_me! : Ctx, {} => Try({}, Str)
forget_me! = |ctx, {}| {
	gone = ctx.db.messages_by_sender.delete!(ctx.sender)
	Log.info!("forgot ${gone.to_str()} messages")
	Ok({})
}

# Shows that nothing of a reducer that crashes is kept.
send_then_crash! : Ctx, { text : Str } => Try({}, Str)
send_then_crash! = |ctx, { text }| {
	_ = send!(ctx, { tags: [], text })
	crash "crashed after sending"
}

app [database] { stdb: platform "../../platform/main.roc" }

import stdb.Reducer
import stdb.Table

# Refused: SpacetimeDB has no decimal type, so the platform's encoding has no `parse_dec`.
Price : { id : U64, amount : Dec }

prices : Table(Price)
prices = Table.public("price")

database = { tables: [prices.def()], reducers: [] }

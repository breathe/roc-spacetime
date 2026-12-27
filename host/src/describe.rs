//! From what the Roc app says of itself to the module definition SpacetimeDB reads.

use spacetimedb_lib::RawModuleDef;
use spacetimedb_lib::bsatn;
use spacetimedb_lib::db::raw_def::v9::{Lifecycle, TableAccess, btree};
use spacetimedb_lib::db::raw_def::v10::{RawModuleDefV10, RawModuleDefV10Builder};
use spacetimedb_lib::de::Deserialize;
use spacetimedb_lib::sats::{self, AlgebraicType, AlgebraicValue, ProductType};
use std::collections::BTreeMap;

/// What `roc_describe_module` returns, as BSATN. Fields are in the alphabetical order of
/// their names, which is the order Roc writes a record's.
#[derive(Debug, Deserialize)]
#[sats(crate = sats)]
pub struct ModuleDesc {
    pub reducers: Vec<ReducerDesc>,
    pub tables: Vec<TableDesc>,
    pub views: Vec<ViewDesc>,
}

#[derive(Debug, Deserialize)]
#[sats(crate = sats)]
pub struct ViewDesc {
    pub name: String,
    /// The table whose rows it has.
    pub table: String,
}

#[derive(Debug, Deserialize)]
#[sats(crate = sats)]
pub struct ReducerDesc {
    /// 0, or which event the reducer is run by: see [`lifecycle`].
    pub lifecycle: u8,
    pub name: String,
    /// The parameters' `ProductType`, as BSATN.
    pub params: Vec<u8>,
}

#[derive(Debug, Deserialize)]
#[sats(crate = sats)]
pub struct DefaultDesc {
    pub column: String,
    /// Of the column's type, as BSATN.
    pub value: Vec<u8>,
}

#[derive(Debug, Deserialize)]
#[sats(crate = sats)]
pub struct TableDesc {
    pub auto_inc: Vec<String>,
    pub defaults: Vec<DefaultDesc>,
    pub indexed: Vec<String>,
    pub is_public: bool,
    pub name: String,
    pub primary_key: Vec<String>,
    /// The row's `ProductType`, as BSATN.
    pub ty: Vec<u8>,
    pub unique: Vec<String>,
}

fn lifecycle(number: u8) -> Result<Option<Lifecycle>, String> {
    match number {
        0 => Ok(None),
        1 => Ok(Some(Lifecycle::Init)),
        2 => Ok(Some(Lifecycle::OnConnect)),
        3 => Ok(Some(Lifecycle::OnDisconnect)),
        other => Err(format!("no lifecycle event has the number {other}")),
    }
}

/// The definition of the module `described`, as `__describe_module__` gives it.
pub fn module_def(described: &[u8]) -> Result<Vec<u8>, String> {
    let desc: ModuleDesc = bsatn::from_slice(described).map_err(|e| format!("the module's description: {e}"))?;
    bsatn::to_vec(&RawModuleDef::V10(build(desc)?)).map_err(|e| e.to_string())
}

fn build(desc: ModuleDesc) -> Result<RawModuleDefV10, String> {
    let mut module = RawModuleDefV10Builder::new();
    let mut rows = BTreeMap::new();
    for table in desc.tables {
        let mut row = product(&table.ty).map_err(|e| format!("the rows of {}: {e}", table.name))?;
        let types: Vec<_> = row.elements.iter().map(|e| e.algebraic_type.clone()).collect();
        name_parts(&mut module, &pascal(&table.name), &mut row);
        let column = |name: &String| {
            row.elements
                .iter()
                .position(|e| e.name.as_ref().is_some_and(|n| **n == **name))
                .map(|at| at as u16)
                .ok_or_else(|| format!("{} has no column {name}", table.name))
        };
        let columns = |names: &[String]| names.iter().map(column).collect::<Result<Vec<_>, _>>();
        let (primary_key, unique) = (columns(&table.primary_key)?, columns(&table.unique)?);
        let (indexed, auto_inc) = (columns(&table.indexed)?, columns(&table.auto_inc)?);
        let defaults = table.defaults.iter().map(|default| {
            let at = column(&default.column)?;
            let value = AlgebraicValue::decode(&types[at as usize], &mut &*default.value)
                .map_err(|e| format!("the default of {}.{}: {e}", table.name, default.column))?;
            Ok((at, value))
        });
        let defaults = defaults.collect::<Result<Vec<_>, String>>()?;

        let ty = module.add_algebraic_type([], pascal(&table.name), row.clone().into(), true);
        rows.insert(table.name.clone(), ty);
        let mut built = module.build_table(table.name.clone(), ty).with_access(if table.is_public {
            TableAccess::Public
        } else {
            TableAccess::Private
        });
        for column in primary_key {
            built = built.with_primary_key(column);
        }
        for column in unique {
            built = built.with_unique_constraint(column);
        }
        for (column, name) in indexed.into_iter().zip(&table.indexed) {
            built = built.with_index(btree(column), format!("{}_{name}_idx_btree", table.name), name.clone());
        }
        for column in auto_inc {
            built = built.with_column_sequence(column);
        }
        for (column, value) in defaults {
            built = built.with_default_column_value(column, value);
        }
        built.finish();
    }
    for reducer in desc.reducers {
        let mut params = product(&reducer.params).map_err(|e| format!("the arguments of {}: {e}", reducer.name))?;
        name_parts(&mut module, &pascal(&reducer.name), &mut params);
        match lifecycle(reducer.lifecycle)? {
            Some(event) => module.add_lifecycle_reducer(event, reducer.name.clone(), params),
            None => module.add_reducer(reducer.name.clone(), params),
        }
    }
    for (at, view) in desc.views.into_iter().enumerate() {
        let row =
            rows.get(&view.table).ok_or_else(|| format!("the view {} is of no table {}", view.name, view.table))?;
        // What tells SpacetimeDB that the view answers with a query and not with rows.
        let query = AlgebraicType::product([("__query__", AlgebraicType::Ref(*row))]);
        module.add_view(view.name, at, true, true, ProductType::unit(), query);
    }
    Ok(module.finish())
}

fn product(ty: &[u8]) -> Result<ProductType, String> {
    match bsatn::from_slice(ty).map_err(|e| e.to_string())? {
        AlgebraicType::Product(product) => Ok(product),
        other => Err(format!("are {other:?}, not a record")),
    }
}

/// SpacetimeDB wants every record and union inside a record to be a type with a name, for the
/// clients it generates. In Roc it may have none, so it is called by where it is:
/// `PersonAddress`.
fn name_parts(module: &mut RawModuleDefV10Builder, path: &str, product: &mut ProductType) {
    for element in product.elements.iter_mut() {
        let name = element.name.as_ref().map(|n| pascal(n)).unwrap_or_default();
        name_type(module, &format!("{path}{name}"), &mut element.algebraic_type);
    }
}

fn name_type(module: &mut RawModuleDefV10Builder, path: &str, ty: &mut AlgebraicType) {
    match ty {
        AlgebraicType::Array(array) => name_type(module, path, &mut array.elem_ty),
        AlgebraicType::Sum(sum) => {
            if let Some(some) = sum.as_option_mut() {
                return name_type(module, path, some);
            }
            for variant in sum.variants.iter_mut().filter(|variant| !variant.algebraic_type.is_unit()) {
                let name = variant.name().map(|n| pascal(n)).unwrap_or_default();
                name_type(module, &format!("{path}{name}"), &mut variant.algebraic_type);
            }
            let named = module.add_algebraic_type([], path.to_owned(), ty.clone(), true);
            *ty = AlgebraicType::Ref(named);
        }
        // An identity or a time is a record too, of a kind SpacetimeDB knows already.
        AlgebraicType::Product(product) if !product.is_special() => {
            name_parts(module, path, product);
            let named = module.add_algebraic_type([], path.to_owned(), ty.clone(), true);
            *ty = AlgebraicType::Ref(named);
        }
        _ => {}
    }
}

/// `chat_message` as `ChatMessage`.
fn pascal(name: &str) -> String {
    name.split('_')
        .flat_map(|word| {
            let mut letters = word.chars();
            letters.next().map(|first| first.to_uppercase().chain(letters).collect::<String>())
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use spacetimedb_lib::sats::ProductType;

    fn record<const N: usize>(fields: [(&'static str, AlgebraicType); N]) -> ProductType {
        ProductType::from(fields)
    }

    #[test]
    fn a_view_answers_with_a_query_of_its_tables_rows() {
        let mut desc = ModuleDesc {
            reducers: vec![],
            tables: vec![table("person", record([("id", AlgebraicType::U64)]))],
            views: vec![],
        };
        desc.views.push(ViewDesc { name: "adult".into(), table: "person".into() });
        let def = build(desc).unwrap();
        let row = def.tables().unwrap()[0].product_type_ref;
        assert_eq!(
            def.views().unwrap()[0].return_type,
            AlgebraicType::product([("__query__", AlgebraicType::Ref(row))])
        );
    }

    fn table(name: &str, row: ProductType) -> TableDesc {
        TableDesc {
            auto_inc: vec![],
            defaults: vec![],
            indexed: vec![],
            is_public: true,
            name: name.into(),
            primary_key: vec![],
            ty: bsatn::to_vec(&AlgebraicType::Product(row)).unwrap(),
            unique: vec![],
        }
    }

    fn built(tables: Vec<TableDesc>) -> Result<RawModuleDefV10, String> {
        build(ModuleDesc { reducers: vec![], tables, views: vec![] })
    }

    #[test]
    fn records_in_a_row_are_types_named_by_where_they_are() {
        let place = AlgebraicType::Product(record([("city", AlgebraicType::String)]));
        let row = record([
            ("home_address", place.clone()),
            ("id", AlgebraicType::U64),
            ("past", AlgebraicType::array(place.clone())),
            ("work", AlgebraicType::option(place)),
        ]);
        let def = built(vec![table("club_member", row)]).unwrap();
        let names: Vec<_> = def.types().unwrap().iter().map(|ty| ty.source_name.source_name.to_string()).collect();
        assert_eq!(names, ["ClubMemberHomeAddress", "ClubMemberPast", "ClubMemberWork", "ClubMember"]);
        let types = &def.typespace().unwrap().types;
        let AlgebraicType::Product(row) = &types[def.tables().unwrap()[0].product_type_ref.idx()] else {
            panic!("a row is a record")
        };
        assert!(row.elements.iter().all(|column| !matches!(column.algebraic_type, AlgebraicType::Product(_))));
    }

    #[test]
    fn an_identity_and_a_time_stay_what_spacetimedb_knows() {
        let row = record([("at", AlgebraicType::timestamp()), ("who", AlgebraicType::identity())]);
        let def = built(vec![table("visit", row)]).unwrap();
        assert_eq!(def.types().unwrap().len(), 1);
    }

    #[test]
    fn a_union_is_a_type_and_so_is_a_record_in_it() {
        let place = AlgebraicType::Product(record([("city", AlgebraicType::String)]));
        let status = AlgebraicType::sum([("Active", AlgebraicType::unit()), ("Away", place)]);
        let def = built(vec![table("person", record([("status", status)]))]).unwrap();
        let names: Vec<_> = def.types().unwrap().iter().map(|ty| ty.source_name.source_name.to_string()).collect();
        assert_eq!(names, ["PersonStatusAway", "PersonStatus", "Person"]);
    }

    #[test]
    fn a_default_is_of_its_columns_type() {
        let row = || record([("id", AlgebraicType::U64), ("zip", AlgebraicType::U32)]);
        let with = |value: &[u8]| {
            let mut person = table("person", row());
            person.defaults.push(DefaultDesc { column: "zip".into(), value: value.into() });
            built(vec![person])
        };
        let def = with(&7u32.to_le_bytes()).unwrap();
        let default = &def.tables().unwrap()[0].default_values[0];
        assert_eq!((default.col_id.idx(), &*default.value), (1, 7u32.to_le_bytes().as_slice()));
        assert!(with(&[7]).unwrap_err().starts_with("the default of person.zip"));
    }

    #[test]
    fn a_key_is_a_position_and_an_index_is_named_for_its_column() {
        let mut person = table("person", record([("age", AlgebraicType::U8), ("id", AlgebraicType::U64)]));
        for list in [&mut person.primary_key, &mut person.unique, &mut person.indexed, &mut person.auto_inc] {
            list.push("id".into());
        }
        let def = built(vec![person]).unwrap();
        let table = &def.tables().unwrap()[0];
        assert_eq!(table.primary_key.as_singleton().map(|column| column.idx()), Some(1));
        assert_eq!(table.indexes[0].source_name.as_deref(), Some("person_id_idx_btree"));
        assert_eq!((table.constraints.len(), table.sequences.len()), (1, 1));
    }

    #[test]
    fn a_column_that_is_not_there_is_named() {
        let mut person = table("person", record([("id", AlgebraicType::U64)]));
        person.indexed.push("agee".into());
        assert_eq!(built(vec![person]).unwrap_err(), "person has no column agee");
    }
}

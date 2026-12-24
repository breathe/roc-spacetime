//! What SpacetimeDB filled in of a row, put into the row.

use spacetimedb_lib::bsatn;
use spacetimedb_lib::sats::{AlgebraicType, AlgebraicValue, ProductValue};

/// `row`, of the type `ty`, with each column of `sequences` that asked for a number, by
/// being 0, given the next of `generated`: only those columns are in it, in their order.
pub fn with_generated(row: &[u8], ty: &[u8], sequences: &[u8], mut generated: &[u8]) -> Result<Vec<u8>, String> {
    let ty: AlgebraicType = bsatn::from_slice(ty).map_err(|e| e.to_string())?;
    let AlgebraicType::Product(product) = &ty else {
        return Err("a row's type is not a record".into());
    };
    let mut value: ProductValue = ProductValue::decode(product, &mut &*row).map_err(|e| e.to_string())?;
    for &at in sequences {
        let (Some(column), Some(element)) = (value.elements.get_mut(at as usize), product.elements.get(at as usize))
        else {
            return Err(format!("a row has no column number {at}"));
        };
        if column.is_numeric_zero() {
            *column = AlgebraicValue::decode(&element.algebraic_type, &mut generated).map_err(|e| e.to_string())?;
        }
    }
    bsatn::to_vec(&value).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use spacetimedb_lib::sats::{ProductType, product};

    fn filled(first: u32, second: u64, generated: &[u8]) -> Result<ProductValue, String> {
        let row =
            ProductType::from([("a", AlgebraicType::U32), ("b", AlgebraicType::String), ("c", AlgebraicType::U64)]);
        let ty = bsatn::to_vec(&AlgebraicType::Product(row.clone())).unwrap();
        let bytes = bsatn::to_vec(&product![first, "text", second]).unwrap();
        let stored = with_generated(&bytes, &ty, &[0, 2], generated)?;
        ProductValue::decode(&row, &mut &*stored).map_err(|e| e.to_string())
    }

    #[test]
    fn a_column_of_zero_is_given_its_number() {
        let generated = [7u32.to_le_bytes().as_slice(), &9u64.to_le_bytes()].concat();
        assert_eq!(filled(0, 0, &generated).unwrap(), product![7u32, "text", 9u64]);
    }

    #[test]
    fn a_column_that_said_its_number_keeps_it_and_takes_none() {
        assert_eq!(filled(5, 0, &9u64.to_le_bytes()).unwrap(), product![5u32, "text", 9u64]);
        assert_eq!(filled(5, 6, &[]).unwrap(), product![5u32, "text", 6u64]);
    }

    #[test]
    fn numbers_that_run_out_are_an_error() {
        assert!(filled(0, 0, &7u32.to_le_bytes()).is_err());
    }
}

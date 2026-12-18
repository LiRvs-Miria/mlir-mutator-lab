module {
  %0 = arith.constant 300 : i32
  %1 = arith.trunci %0 : i32 to i16
  %2 = arith.trunci %1 : i16 to i8
}

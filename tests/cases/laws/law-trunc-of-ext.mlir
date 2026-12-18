module {
  %0 = arith.constant -7 : i8
  %1 = arith.extsi %0 : i8 to i32
  %2 = arith.trunci %1 : i32 to i8
}

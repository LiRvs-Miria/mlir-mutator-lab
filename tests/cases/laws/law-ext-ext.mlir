module {
  %0 = arith.constant -7 : i8
  %1 = arith.extsi %0 : i8 to i16
  %2 = arith.extsi %1 : i16 to i32
}

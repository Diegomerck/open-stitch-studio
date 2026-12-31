// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'geometry.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$BezCmd {





@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BezCmd);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'BezCmd()';
}


}

/// @nodoc
class $BezCmdCopyWith<$Res>  {
$BezCmdCopyWith(BezCmd _, $Res Function(BezCmd) __);
}


/// Adds pattern-matching-related methods to [BezCmd].
extension BezCmdPatterns on BezCmd {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>({TResult Function( BezCmd_MoveTo value)?  moveTo,TResult Function( BezCmd_LineTo value)?  lineTo,TResult Function( BezCmd_QuadTo value)?  quadTo,TResult Function( BezCmd_CubicTo value)?  cubicTo,TResult Function( BezCmd_Close value)?  close,required TResult orElse(),}){
final _that = this;
switch (_that) {
case BezCmd_MoveTo() when moveTo != null:
return moveTo(_that);case BezCmd_LineTo() when lineTo != null:
return lineTo(_that);case BezCmd_QuadTo() when quadTo != null:
return quadTo(_that);case BezCmd_CubicTo() when cubicTo != null:
return cubicTo(_that);case BezCmd_Close() when close != null:
return close(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>({required TResult Function( BezCmd_MoveTo value)  moveTo,required TResult Function( BezCmd_LineTo value)  lineTo,required TResult Function( BezCmd_QuadTo value)  quadTo,required TResult Function( BezCmd_CubicTo value)  cubicTo,required TResult Function( BezCmd_Close value)  close,}){
final _that = this;
switch (_that) {
case BezCmd_MoveTo():
return moveTo(_that);case BezCmd_LineTo():
return lineTo(_that);case BezCmd_QuadTo():
return quadTo(_that);case BezCmd_CubicTo():
return cubicTo(_that);case BezCmd_Close():
return close(_that);}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>({TResult? Function( BezCmd_MoveTo value)?  moveTo,TResult? Function( BezCmd_LineTo value)?  lineTo,TResult? Function( BezCmd_QuadTo value)?  quadTo,TResult? Function( BezCmd_CubicTo value)?  cubicTo,TResult? Function( BezCmd_Close value)?  close,}){
final _that = this;
switch (_that) {
case BezCmd_MoveTo() when moveTo != null:
return moveTo(_that);case BezCmd_LineTo() when lineTo != null:
return lineTo(_that);case BezCmd_QuadTo() when quadTo != null:
return quadTo(_that);case BezCmd_CubicTo() when cubicTo != null:
return cubicTo(_that);case BezCmd_Close() when close != null:
return close(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>({TResult Function( double x,  double y)?  moveTo,TResult Function( double x,  double y)?  lineTo,TResult Function( double x1,  double y1,  double x,  double y)?  quadTo,TResult Function( double x1,  double y1,  double x2,  double y2,  double x,  double y)?  cubicTo,TResult Function()?  close,required TResult orElse(),}) {final _that = this;
switch (_that) {
case BezCmd_MoveTo() when moveTo != null:
return moveTo(_that.x,_that.y);case BezCmd_LineTo() when lineTo != null:
return lineTo(_that.x,_that.y);case BezCmd_QuadTo() when quadTo != null:
return quadTo(_that.x1,_that.y1,_that.x,_that.y);case BezCmd_CubicTo() when cubicTo != null:
return cubicTo(_that.x1,_that.y1,_that.x2,_that.y2,_that.x,_that.y);case BezCmd_Close() when close != null:
return close();case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>({required TResult Function( double x,  double y)  moveTo,required TResult Function( double x,  double y)  lineTo,required TResult Function( double x1,  double y1,  double x,  double y)  quadTo,required TResult Function( double x1,  double y1,  double x2,  double y2,  double x,  double y)  cubicTo,required TResult Function()  close,}) {final _that = this;
switch (_that) {
case BezCmd_MoveTo():
return moveTo(_that.x,_that.y);case BezCmd_LineTo():
return lineTo(_that.x,_that.y);case BezCmd_QuadTo():
return quadTo(_that.x1,_that.y1,_that.x,_that.y);case BezCmd_CubicTo():
return cubicTo(_that.x1,_that.y1,_that.x2,_that.y2,_that.x,_that.y);case BezCmd_Close():
return close();}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>({TResult? Function( double x,  double y)?  moveTo,TResult? Function( double x,  double y)?  lineTo,TResult? Function( double x1,  double y1,  double x,  double y)?  quadTo,TResult? Function( double x1,  double y1,  double x2,  double y2,  double x,  double y)?  cubicTo,TResult? Function()?  close,}) {final _that = this;
switch (_that) {
case BezCmd_MoveTo() when moveTo != null:
return moveTo(_that.x,_that.y);case BezCmd_LineTo() when lineTo != null:
return lineTo(_that.x,_that.y);case BezCmd_QuadTo() when quadTo != null:
return quadTo(_that.x1,_that.y1,_that.x,_that.y);case BezCmd_CubicTo() when cubicTo != null:
return cubicTo(_that.x1,_that.y1,_that.x2,_that.y2,_that.x,_that.y);case BezCmd_Close() when close != null:
return close();case _:
  return null;

}
}

}

/// @nodoc


class BezCmd_MoveTo extends BezCmd {
  const BezCmd_MoveTo({required this.x, required this.y}): super._();
  

 final  double x;
 final  double y;

/// Create a copy of BezCmd
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BezCmd_MoveToCopyWith<BezCmd_MoveTo> get copyWith => _$BezCmd_MoveToCopyWithImpl<BezCmd_MoveTo>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BezCmd_MoveTo&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y));
}


@override
int get hashCode => Object.hash(runtimeType,x,y);

@override
String toString() {
  return 'BezCmd.moveTo(x: $x, y: $y)';
}


}

/// @nodoc
abstract mixin class $BezCmd_MoveToCopyWith<$Res> implements $BezCmdCopyWith<$Res> {
  factory $BezCmd_MoveToCopyWith(BezCmd_MoveTo value, $Res Function(BezCmd_MoveTo) _then) = _$BezCmd_MoveToCopyWithImpl;
@useResult
$Res call({
 double x, double y
});




}
/// @nodoc
class _$BezCmd_MoveToCopyWithImpl<$Res>
    implements $BezCmd_MoveToCopyWith<$Res> {
  _$BezCmd_MoveToCopyWithImpl(this._self, this._then);

  final BezCmd_MoveTo _self;
  final $Res Function(BezCmd_MoveTo) _then;

/// Create a copy of BezCmd
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? x = null,Object? y = null,}) {
  return _then(BezCmd_MoveTo(
x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class BezCmd_LineTo extends BezCmd {
  const BezCmd_LineTo({required this.x, required this.y}): super._();
  

 final  double x;
 final  double y;

/// Create a copy of BezCmd
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BezCmd_LineToCopyWith<BezCmd_LineTo> get copyWith => _$BezCmd_LineToCopyWithImpl<BezCmd_LineTo>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BezCmd_LineTo&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y));
}


@override
int get hashCode => Object.hash(runtimeType,x,y);

@override
String toString() {
  return 'BezCmd.lineTo(x: $x, y: $y)';
}


}

/// @nodoc
abstract mixin class $BezCmd_LineToCopyWith<$Res> implements $BezCmdCopyWith<$Res> {
  factory $BezCmd_LineToCopyWith(BezCmd_LineTo value, $Res Function(BezCmd_LineTo) _then) = _$BezCmd_LineToCopyWithImpl;
@useResult
$Res call({
 double x, double y
});




}
/// @nodoc
class _$BezCmd_LineToCopyWithImpl<$Res>
    implements $BezCmd_LineToCopyWith<$Res> {
  _$BezCmd_LineToCopyWithImpl(this._self, this._then);

  final BezCmd_LineTo _self;
  final $Res Function(BezCmd_LineTo) _then;

/// Create a copy of BezCmd
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? x = null,Object? y = null,}) {
  return _then(BezCmd_LineTo(
x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class BezCmd_QuadTo extends BezCmd {
  const BezCmd_QuadTo({required this.x1, required this.y1, required this.x, required this.y}): super._();
  

 final  double x1;
 final  double y1;
 final  double x;
 final  double y;

/// Create a copy of BezCmd
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BezCmd_QuadToCopyWith<BezCmd_QuadTo> get copyWith => _$BezCmd_QuadToCopyWithImpl<BezCmd_QuadTo>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BezCmd_QuadTo&&(identical(other.x1, x1) || other.x1 == x1)&&(identical(other.y1, y1) || other.y1 == y1)&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y));
}


@override
int get hashCode => Object.hash(runtimeType,x1,y1,x,y);

@override
String toString() {
  return 'BezCmd.quadTo(x1: $x1, y1: $y1, x: $x, y: $y)';
}


}

/// @nodoc
abstract mixin class $BezCmd_QuadToCopyWith<$Res> implements $BezCmdCopyWith<$Res> {
  factory $BezCmd_QuadToCopyWith(BezCmd_QuadTo value, $Res Function(BezCmd_QuadTo) _then) = _$BezCmd_QuadToCopyWithImpl;
@useResult
$Res call({
 double x1, double y1, double x, double y
});




}
/// @nodoc
class _$BezCmd_QuadToCopyWithImpl<$Res>
    implements $BezCmd_QuadToCopyWith<$Res> {
  _$BezCmd_QuadToCopyWithImpl(this._self, this._then);

  final BezCmd_QuadTo _self;
  final $Res Function(BezCmd_QuadTo) _then;

/// Create a copy of BezCmd
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? x1 = null,Object? y1 = null,Object? x = null,Object? y = null,}) {
  return _then(BezCmd_QuadTo(
x1: null == x1 ? _self.x1 : x1 // ignore: cast_nullable_to_non_nullable
as double,y1: null == y1 ? _self.y1 : y1 // ignore: cast_nullable_to_non_nullable
as double,x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class BezCmd_CubicTo extends BezCmd {
  const BezCmd_CubicTo({required this.x1, required this.y1, required this.x2, required this.y2, required this.x, required this.y}): super._();
  

 final  double x1;
 final  double y1;
 final  double x2;
 final  double y2;
 final  double x;
 final  double y;

/// Create a copy of BezCmd
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$BezCmd_CubicToCopyWith<BezCmd_CubicTo> get copyWith => _$BezCmd_CubicToCopyWithImpl<BezCmd_CubicTo>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BezCmd_CubicTo&&(identical(other.x1, x1) || other.x1 == x1)&&(identical(other.y1, y1) || other.y1 == y1)&&(identical(other.x2, x2) || other.x2 == x2)&&(identical(other.y2, y2) || other.y2 == y2)&&(identical(other.x, x) || other.x == x)&&(identical(other.y, y) || other.y == y));
}


@override
int get hashCode => Object.hash(runtimeType,x1,y1,x2,y2,x,y);

@override
String toString() {
  return 'BezCmd.cubicTo(x1: $x1, y1: $y1, x2: $x2, y2: $y2, x: $x, y: $y)';
}


}

/// @nodoc
abstract mixin class $BezCmd_CubicToCopyWith<$Res> implements $BezCmdCopyWith<$Res> {
  factory $BezCmd_CubicToCopyWith(BezCmd_CubicTo value, $Res Function(BezCmd_CubicTo) _then) = _$BezCmd_CubicToCopyWithImpl;
@useResult
$Res call({
 double x1, double y1, double x2, double y2, double x, double y
});




}
/// @nodoc
class _$BezCmd_CubicToCopyWithImpl<$Res>
    implements $BezCmd_CubicToCopyWith<$Res> {
  _$BezCmd_CubicToCopyWithImpl(this._self, this._then);

  final BezCmd_CubicTo _self;
  final $Res Function(BezCmd_CubicTo) _then;

/// Create a copy of BezCmd
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') $Res call({Object? x1 = null,Object? y1 = null,Object? x2 = null,Object? y2 = null,Object? x = null,Object? y = null,}) {
  return _then(BezCmd_CubicTo(
x1: null == x1 ? _self.x1 : x1 // ignore: cast_nullable_to_non_nullable
as double,y1: null == y1 ? _self.y1 : y1 // ignore: cast_nullable_to_non_nullable
as double,x2: null == x2 ? _self.x2 : x2 // ignore: cast_nullable_to_non_nullable
as double,y2: null == y2 ? _self.y2 : y2 // ignore: cast_nullable_to_non_nullable
as double,x: null == x ? _self.x : x // ignore: cast_nullable_to_non_nullable
as double,y: null == y ? _self.y : y // ignore: cast_nullable_to_non_nullable
as double,
  ));
}


}

/// @nodoc


class BezCmd_Close extends BezCmd {
  const BezCmd_Close(): super._();
  






@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is BezCmd_Close);
}


@override
int get hashCode => runtimeType.hashCode;

@override
String toString() {
  return 'BezCmd.close()';
}


}




// dart format on

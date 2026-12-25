import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

const List<String> kSupportedThaiReadingFonts = ['Noto Sans Thai', 'Sarabun'];

String normalizeThaiReadingFont(String? font) =>
    font == 'Sarabun' ? 'Sarabun' : 'Noto Sans Thai';

TextStyle thaiReadingTextStyle(
  String fontFamily, {
  double? fontSize,
  FontWeight? fontWeight,
  Color? color,
  double? height,
  double? letterSpacing,
}) {
  if (normalizeThaiReadingFont(fontFamily) == 'Sarabun') {
    return GoogleFonts.sarabun(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }
  return GoogleFonts.notoSansThai(
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
  );
}

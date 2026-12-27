/// Which 3D model wears the clothes.
enum Figure {
  woman('Woman', 'w_'),
  man('Man', 'm_'),
  neutral('Neutral', 'on_');

  final String label;
  final String prefix; // of its pictures in assets/showroom: `w_shirt.bin`
  const Figure(this.label, this.prefix);
}

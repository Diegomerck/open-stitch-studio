/// Web/WASM fallback where local filesystem paths from CLI arguments are not
/// accessible.
Future<String> readStartupProjectFileTextImpl(String path) {
  throw UnsupportedError(
    'Reading local file paths by CLI argument is not supported on web.',
  );
}

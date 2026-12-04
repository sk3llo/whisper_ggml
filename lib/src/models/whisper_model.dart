/// Available whisper models
enum WhisperModel {
  /// tiny model for all languages
  tiny(
    'tiny',
    77691713,
    'be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21',
  ),

  /// base model for all languages
  base(
    'base',
    147951465,
    '60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe',
  ),

  /// small model for all languages
  small(
    'small',
    487601967,
    '1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b',
  ),

  /// medium model for all languages
  medium(
    'medium',
    1533763059,
    '6c14d5adee5f86394037b4e4e8b59f1673b6cee10e3cf0b11bbdbee79c156208',
  ),

  /// large model for all languages
  large(
    'large-v3',
    3095033483,
    '64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2',
  ),

  /// tiny model for english only
  tinyEn(
    'tiny.en',
    77704715,
    '921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f',
  ),

  /// base model for english only
  baseEn(
    'base.en',
    147964211,
    'a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002',
  ),

  /// small model for english only
  smallEn(
    'small.en',
    487614201,
    'c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d',
  ),

  /// medium model for english only
  mediumEn(
    'medium.en',
    1533774781,
    'cc37e93478338ec7700281a7ac30a10128929eb8f427dda2e865faa8f6da4356',
  ),

  /// small english-only model with tinydiarize speaker-turn detection;
  /// use together with `diarize: true` to get
  /// `WhisperTranscribeSegment.speakerTurnNext`
  smallEnTdrz(
    'small.en-tdrz',
    487614184,
    'ceac3ec06d1d98ef71aec665283564631055fd6129b79d8e1be4f9cc33cc54b4',
  );

  const WhisperModel(this.modelName, this.sizeBytes, this.sha256);

  /// Public name of model
  final String modelName;

  /// Size in bytes of the file at [modelUri].
  final int sizeBytes;

  /// SHA-256 of the file at [modelUri], lowercase hex, as Hugging Face
  /// publishes it for that file.
  final String sha256;

  /// Huggingface url to download model
  Uri get modelUri {
    // tinydiarize models live in a different HF repo; same special case
    // as upstream whisper.cpp's download-ggml-model script.
    final String repo = modelName.contains('tdrz')
        ? 'akashmjn/tinydiarize-whisper.cpp'
        : 'ggerganov/whisper.cpp';
    return Uri.parse(
      'https://huggingface.co/$repo/resolve/main/ggml-$modelName.bin',
    );
  }
}

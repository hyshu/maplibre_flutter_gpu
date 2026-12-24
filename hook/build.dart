import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:hooks/hooks.dart';

import 'package:maplibre_flutter_gpu/src/native/desktop_artifacts.dart';

void main(List<String> args) async => await build(args, (input, output) async {
  await bundleDesktopBridge(input, output);

  final packageRoot = input.packageRoot;

  // Find impellerc in the Flutter SDK.
  final dartExec = Uri.file(Platform.resolvedExecutable);
  Uri? cacheDir;
  for (var i = dartExec.pathSegments.length - 1; i >= 0; i--) {
    if (dartExec.pathSegments[i] == 'dart-sdk' ||
        dartExec.pathSegments[i] == 'artifacts') {
      cacheDir = dartExec.replace(
        pathSegments: dartExec.pathSegments.sublist(0, i) + [''],
      );
      break;
    }
  }
  if (cacheDir == null) {
    throw Exception('Unable to find Flutter SDK cache directory');
  }

  final engineArtifactsDir = cacheDir.resolve('./artifacts/engine/');
  final abi = Abi.current();
  final impellercLocation = switch (Platform.operatingSystem) {
    'linux' => switch (abi) {
      .linuxX64 => 'linux-x64/impellerc',
      .linuxArm64 => 'linux-arm64/impellerc',
      _ => throw UnsupportedError(
        'Shader compilation is not supported on Linux $abi',
      ),
    },
    'macos' => 'darwin-x64/impellerc',
    'windows' => switch (abi) {
      .windowsX64 => 'windows-x64/impellerc.exe',
      .windowsArm64 => 'windows-arm64/impellerc.exe',
      _ => throw UnsupportedError(
        'Shader compilation is not supported on Windows $abi',
      ),
    },
    final platform => throw UnsupportedError(
      'Shader compilation is not supported on $platform',
    ),
  };
  final impellercExec = engineArtifactsDir.resolve(impellercLocation);
  if (!await File(impellercExec.toFilePath()).exists()) {
    throw Exception(
      'Unable to find impellerc at ${impellercExec.toFilePath()}',
    );
  }

  final shadersDir = packageRoot.resolve('shaders/');
  final outDir = Directory.fromUri(
    packageRoot.resolve('assets/shaderbundles/'),
  );
  await outDir.create(recursive: true);
  final shaderLibPath = impellercExec.resolve('./shader_lib');

  // Build all shader bundles
  for (final name in ['MapShaders']) {
    final manifestFile = shadersDir.resolve('$name.shaderbundle.json');
    if (!await File(manifestFile.toFilePath()).exists()) continue;

    final manifest = await File(manifestFile.toFilePath()).readAsString();
    final decodedManifest = json.decode(manifest) as Map<String, dynamic>;

    // Declare inputs so the hooks framework reruns this hook when the
    // manifest or any shader source changes (otherwise the cached bundle
    // is reused and shader edits silently don't take effect).
    output.dependencies.add(manifestFile);
    // Build both projections from the same source. Planar pipelines keep
    // their original bindings and never evaluate globe math.
    final variants = <String, dynamic>{};
    for (final shader in decodedManifest.entries) {
      final entry = shader.value;
      if (entry is Map<String, dynamic> && entry.containsKey('file')) {
        final relPath = entry['file'] as String;
        final resolved = shadersDir.resolve(relPath);
        output.dependencies.add(resolved);
        final hasGlobe = entry.remove('globe') == true;
        final defines = (entry.remove('defines') as List<dynamic>? ?? [])
            .cast<String>();
        Future<String> sourceFor(String key, List<String> macros) async {
          if (macros.isEmpty) return resolved.toFilePath();
          const version = '#version 460 core';
          final source = await File.fromUri(resolved).readAsString();
          final variant = File.fromUri(
            input.outputDirectory.resolve('${key}_$relPath'),
          );
          final header = [
            version,
            for (final macro in macros) '#define $macro',
          ].join('\n');
          await variant.writeAsString(source.replaceFirst(version, header));

          return variant.path;
        }

        entry['file'] = await sourceFor(shader.key, defines);
        if (hasGlobe) {
          final key = 'Globe${shader.key}';
          variants[key] = {
            ...entry,
            'file': await sourceFor(key, [...defines, 'MLN_GLOBE']),
          };
        }
      }
    }

    // Shared shader sources are included by name from the shader directory.
    await for (final entity in Directory.fromUri(shadersDir).list()) {
      if (entity is File && entity.path.endsWith('.glsl')) {
        output.dependencies.add(entity.uri);
      }
    }

    decodedManifest.addAll(variants);
    final resolvedManifest = json.encode(decodedManifest);
    final outFile = outDir.uri.resolve('$name.shaderbundle');

    final result = Process.runSync(impellercExec.toFilePath(), [
      '--sl=${outFile.toFilePath()}',
      '--shader-bundle=$resolvedManifest',
      '--include=${shaderLibPath.toFilePath()}',
      '--include=${shadersDir.toFilePath()}',
      // Data-driven uint uniforms and bitwise masks require GLSL ES 3.00
      // on Impeller's OpenGLES backend.
      '--gles-language-version=300',
    ], workingDirectory: packageRoot.toFilePath());
    if (result.exitCode != 0) {
      throw Exception(
        'Failed to build $name: ${result.stderr}\n${result.stdout}',
      );
    }
  }
});

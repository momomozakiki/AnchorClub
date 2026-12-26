import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import 'file_kinds.dart';
import 'file_make.dart' hide openFile;

typedef PickedFile = ({Uint8List bytes, String name});

/// What the phone itself does with files: its photo picker, its camera, its document picker, its other apps. The pickers belong to the phone
/// and hand over only what the member chose, so the app asks for no permission to look at their photos.
class PhoneFiles {
  const PhoneFiles();

  /// Null when the member changed their mind.
  Future<PickedFile?> photo({required bool camera}) => _take(() => ImagePicker().pickImage(source: camera ? ImageSource.camera : ImageSource.gallery, requestFullMetadata: false),
      camera ? 'The camera can\'t be opened. Allow it in the phone\'s settings, under Apps.' : 'Your photos can\'t be opened right now.');

  Future<PickedFile?> document() => _take(
      () => openFile(acceptedTypeGroups: [
            XTypeGroup(
                label: 'Documents',
                extensions: documentEndings,
                mimeTypes: documentTypes,
                uniformTypeIdentifiers: const ['com.adobe.pdf', 'public.plain-text', 'org.openxmlformats.wordprocessingml.document', 'org.openxmlformats.spreadsheetml.sheet', 'org.openxmlformats.presentationml.presentation'])
          ]),
      'Your documents can\'t be opened right now.');

  Future<PickedFile?> _take(Future<XFile?> Function() pick, String problem) async {
    final XFile? x;
    try {
      x = await pick();
    } on PlatformException {
      throw FileTrouble(problem);
    }
    if (x == null) return null;
    try {
      if (await x.length() > 60000000) throw const FileTrouble('This file is too large.');
      return (bytes: await x.readAsBytes(), name: x.name);
    } on FileSystemException {
      throw const FileTrouble('This file can\'t be read.');
    } finally {
      // The picker leaves a copy in the app's own passing folder. Chat keeps one copy, in its own.
      if (x.path.contains('/cache/') || x.path.contains('/tmp/')) {
        try {
          await File(x.path).delete();
        } on FileSystemException {
          // The phone empties that folder by itself.
        }
      }
    }
  }

  Future<ReadyFile> readyToSend(PickedFile f, {required bool photo}) async => photo ? await readyPhoto(f.bytes) : readyDocument(f.bytes, f.name);
  Future<Uint8List> readyPicture(Uint8List photo) => readyGroupPicture(photo);

  /// Shows a document in the phone's own app for it, which may only read it. Returns what went wrong, or null.
  Future<String?> show(File file, String type) async {
    final r = await OpenFilex.open(file.path, type: type);
    return switch (r.type) {
      ResultType.done => null,
      ResultType.noAppToOpen => 'This phone has no app for ${kindName(type)} files.',
      ResultType.fileNotFound => 'This file isn\'t on this phone any more.',
      _ => 'This file can\'t be opened right now.',
    };
  }

  /// The phone's own window to save or share.
  Future<void> share(File file, String type, String name) async {
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: type)], fileNameOverrides: [name]));
  }
}

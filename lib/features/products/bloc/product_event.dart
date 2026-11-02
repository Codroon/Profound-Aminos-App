import 'dart:io';

import 'package:equatable/equatable.dart';

abstract class ProductEvent extends Equatable {
  const ProductEvent();
  @override
  List<Object?> get props => [];
}

class FetchProducts extends ProductEvent {
  final int page;
  final int perPage;
  final String? searchTerm;
  final bool forceRefresh;

  const FetchProducts({
    this.page = 1,
    this.perPage = 20,
    this.searchTerm,
    this.forceRefresh = false,
  });

  @override
  List<Object?> get props => [page, perPage, searchTerm, forceRefresh];
}

class CreateProduct extends ProductEvent {
  final Map<String, dynamic> data;
  final List<File> images;

  const CreateProduct(this.data, {required this.images});

  @override
  List<Object?> get props => [data, images];
}

class UpdateProduct extends ProductEvent {
  final int id;
  final Map<String, dynamic> data;
  final List<File> newImages; // New images to upload
  /// Images the product already had that should stay, in display order, as
  /// WooCommerce image references: `{'id': n}` when the media id is known,
  /// otherwise `{'src': url}`. Referencing by id matters — sending a URL makes
  /// WooCommerce download it again as a brand-new media item on every save.
  final List<Map<String, dynamic>> keptImages;

  /// Whether the admin changed the image set at all. When false the request
  /// leaves `images` out entirely instead of rewriting it.
  final bool imagesChanged;

  const UpdateProduct(
    this.id,
    this.data, {
    this.newImages = const [],
    this.keptImages = const [],
    this.imagesChanged = false,
  });

  @override
  List<Object?> get props => [id, data, newImages, keptImages, imagesChanged];
}

class DeleteProduct extends ProductEvent {
  final int id;

  /// For the activity log; the store no longer has the product to ask.
  final String? name;
  const DeleteProduct(this.id, {this.name});
  @override
  List<Object?> get props => [id, name];
}

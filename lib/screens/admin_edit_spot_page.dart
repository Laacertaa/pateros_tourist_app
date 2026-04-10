import 'dart:io';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart'; // REQUIRED PACKAGE
import 'package:google_maps_flutter/google_maps_flutter.dart';

enum SpotAction { add, edit }

class AdminAddEditSpotPage extends StatefulWidget {
  final SpotAction action;
  final DocumentSnapshot? spotDoc;
  final String? spotId;

  const AdminAddEditSpotPage({
    super.key,
    required this.action,
    this.spotDoc,
    this.spotId,
  });

  @override
  State<AdminAddEditSpotPage> createState() => _AdminAddEditSpotPageState();
}

class _AdminAddEditSpotPageState extends State<AdminAddEditSpotPage> {
  final _formKey = GlobalKey<FormState>();
  final _idController = TextEditingController();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _latController = TextEditingController();
  final _lngController = TextEditingController();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final ImagePicker _picker = ImagePicker();
  final ImageCropper _cropper = ImageCropper(); // ImageCropper instance

  final List<File> _newImages = [];
  List<String> _existingImagePaths = []; // Stores Storage Paths
  List<String> _originalImagePaths = []; // Stores Storage Paths

  File? _newFeaturedImage;
  String? _existingFeaturedImagePath; // Stores Storage Path
  String? _originalFeaturedImagePath; // Stores Storage Path

  bool _isLoading = false;

  List<String> _categories = [];
  String? _selectedCategory;

  // Map-related
  final LatLng _defaultCenter = const LatLng(14.5450, 121.0680);
  late LatLng _selectedLocation = _defaultCenter;
  GoogleMapController? _mapController;
  final Set<Marker> _markers = {};

  // --- HELPER FUNCTION: Convert Storage Path to Download URL ---
  Future<String?> _getDownloadUrlFromPath(String? path) async {
    if (path == null || path.isEmpty) return null;
    try {
      final ref = _storage.ref().child(path);
      return await ref.getDownloadURL();
    } catch (e) {
      debugPrint('Warning: failed to fetch URL for path $path: $e');
      return null;
    }
  }
  // -----------------------------------------------------------------

  // --- CORRECTED HELPER FUNCTION: Crop Image ---
  /// Shows the image cropper UI and returns the cropped file.
  /// The 'cropStyle' parameter was removed as it is not supported by ImageCropper.
  Future<File?> _cropImage(File imageFile, {CropAspectRatio? cropRatio}) async {
    final croppedFile = await _cropper.cropImage(
      sourcePath: imageFile.path,
      compressQuality: 90,
      compressFormat: ImageCompressFormat.jpg,
      aspectRatio: cropRatio, // This controls the required aspect ratio
      uiSettings: [
        AndroidUiSettings(
            toolbarTitle: 'Crop Image',
            toolbarColor: Theme.of(context).primaryColor,
            toolbarWidgetColor: Colors.white,
            initAspectRatio: CropAspectRatioPreset.original,
            lockAspectRatio: false),
        IOSUiSettings(
          title: 'Crop Image',
          rotateButtonsHidden: false,
          rotateClockwiseButtonHidden: false,
        ),
      ],
    );

    if (croppedFile != null) {
      return File(croppedFile.path);
    }
    return null; // Return null if user cancels cropping
  }
  // ---------------------------------------------

  @override
  void initState() {
    super.initState();
    _loadCategories();

    if (widget.action == SpotAction.edit) {
      if (widget.spotDoc != null) {
        _loadExistingData(widget.spotDoc!);
      } else if (widget.spotId != null) {
        _idController.text = widget.spotId!;
        _fetchAndLoadById(widget.spotId!);
      }
    } else {
      _updateMarker();
      _latController.text = _defaultCenter.latitude.toString();
      _lngController.text = _defaultCenter.longitude.toString();
    }

    _latController.addListener(_onCoordinateTextChange);
    _lngController.addListener(_onCoordinateTextChange);
  }

  void _onCoordinateTextChange() {
    if (_isLoading) return;

    final newLat = double.tryParse(_latController.text);
    final newLng = double.tryParse(_lngController.text);

    if (newLat != null && newLng != null) {
      final newLocation = LatLng(newLat, newLng);

      if ((_selectedLocation.latitude.toStringAsFixed(6) !=
              newLat.toStringAsFixed(6)) ||
          (_selectedLocation.longitude.toStringAsFixed(6) !=
              newLng.toStringAsFixed(6))) {
        _selectedLocation = newLocation;
        _updateMarker();

        if (_mapController != null) {
          _mapController!
              .animateCamera(CameraUpdate.newLatLng(_selectedLocation));
        }
      }
    }
  }

  Future<void> _loadCategories() async {
    try {
      setState(() => _isLoading = true);

      final catSnap = await _firestore.collection('categories').get();
      if (catSnap.docs.isNotEmpty) {
        final cats = catSnap.docs
            .map((d) => (d.data())['name'] as String?)
            .whereType<String>()
            .toSet()
            .toList();
        cats.sort();
        if (mounted) setState(() => _categories = cats);
      } else {
        final spotsSnap = await _firestore.collection('spots').get();
        final cats = <String>{};
        for (var d in spotsSnap.docs) {
          final data = d.data();
          final c = (data['category'] as String?)?.trim();
          if (c != null && c.isNotEmpty) cats.add(c);
        }
        final list = cats.toList()..sort();
        if (mounted) setState(() => _categories = list);
      }
    } catch (e) {
      debugPrint('Warning: failed to load categories: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _fetchAndLoadById(String spotId) async {
    setState(() => _isLoading = true);
    try {
      final doc = await _firestore.collection('spots').doc(spotId).get();
      if (doc.exists) {
        _loadExistingData(doc);
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Spot not found')));
          Navigator.of(context).pop();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed to load spot: $e')));
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _loadExistingData(DocumentSnapshot doc) {
    _idController.text = doc.id;

    final data = doc.data() as Map<String, dynamic>;
    _nameController.text = data['name'] ?? '';
    _descriptionController.text = data['desc'] ?? '';

    final lat = (data['lat'] as num?)?.toDouble() ?? _defaultCenter.latitude;
    final lng = (data['lng'] as num?)?.toDouble() ?? _defaultCenter.longitude;

    _latController.text = lat.toString();
    _lngController.text = lng.toString();

    _selectedCategory = (data['category'] as String?) ?? _selectedCategory;

    // Gallery images: Now loading stored paths
    _existingImagePaths = List<String>.from(data['imageUrls'] ?? []);
    _originalImagePaths = List<String>.from(_existingImagePaths);

    // Featured image: Now loading stored path
    _existingFeaturedImagePath = data['image'] as String?;
    _originalFeaturedImagePath = _existingFeaturedImagePath;

    _selectedLocation = LatLng(lat, lng);

    _updateMarker();

    if (_categories.isNotEmpty &&
        _selectedCategory != null &&
        !_categories.contains(_selectedCategory)) {
      setState(() {
        _categories = List<String>.from(_categories)..add(_selectedCategory!);
      });
    } else {
      setState(() {});
    }

    if (_mapController != null) {
      _mapController!.animateCamera(CameraUpdate.newLatLng(_selectedLocation));
    }
  }

  void _updateMarker() {
    _markers.clear();
    _markers.add(Marker(
      markerId: const MarkerId('selected'),
      position: _selectedLocation,
      draggable: true,
      onDragEnd: (pos) {
        _onMapTap(pos);
      },
    ));
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _latController.removeListener(_onCoordinateTextChange);
    _lngController.removeListener(_onCoordinateTextChange);

    _idController.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    _latController.dispose();
    _lngController.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  // MODIFIED: Uses the corrected _cropImage signature
  Future<void> _pickFeaturedImage() async {
    final XFile? pickedFile =
        await _picker.pickImage(source: ImageSource.gallery);

    if (pickedFile != null) {
      File selectedFile = File(pickedFile.path);

      // Crop the image with a 4:3 aspect ratio for featured image
      final croppedFile = await _cropImage(
        selectedFile,
        cropRatio: const CropAspectRatio(ratioX: 4, ratioY: 3),
      );

      if (croppedFile != null) {
        setState(() {
          _newFeaturedImage = croppedFile; // Use the cropped file
          _existingFeaturedImagePath = null;
        });
      }
    }
  }

  // MODIFIED: Uses the corrected _cropImage signature
  Future<void> _pickGalleryImage() async {
    final XFile? pickedFile =
        await _picker.pickImage(source: ImageSource.gallery);

    if (pickedFile != null) {
      File selectedFile = File(pickedFile.path);

      // Crop the image with a 1:1 aspect ratio for gallery (square)
      final croppedFile = await _cropImage(
        selectedFile,
        cropRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      );

      if (croppedFile != null) {
        setState(() {
          _newImages.add(croppedFile); // Add the cropped file
        });
      }
    }
  }

  void _removeExistingGalleryImage(String path) {
    setState(() {
      _existingImagePaths.remove(path);
    });
  }

  void _removeNewGalleryImage(File file) {
    setState(() {
      _newImages.remove(file);
    });
  }

  void _removeFeaturedImage() {
    setState(() {
      _newFeaturedImage = null;
      _existingFeaturedImagePath = null;
    });
  }

  void _onMapTap(LatLng latLng) {
    setState(() {
      _selectedLocation = latLng;
      _latController.text = latLng.latitude.toString();
      _lngController.text = latLng.longitude.toString();
      _updateMarker();
      _mapController?.animateCamera(CameraUpdate.newLatLng(latLng));
    });
  }

  /// Upload featured image to Firebase Storage and return the **Storage Path**
  Future<String?> _uploadFeaturedImage(String spotId) async {
    if (_newFeaturedImage == null) return _existingFeaturedImagePath;

    try {
      // MODIFIED: Use the correct path structure: spot_images/{spotId}.jpg
      final targetPath = 'spot_images/$spotId.jpg';
      final imageRef = _storage.ref().child(targetPath);

      // Upload the file
      await imageRef.putFile(_newFeaturedImage!);

      // Delete old featured image if it existed and the path was different
      if (_originalFeaturedImagePath != null &&
          _originalFeaturedImagePath != targetPath) {
        try {
          final ref = _storage.ref().child(_originalFeaturedImagePath!);
          await ref.delete();
        } catch (e) {
          debugPrint('Warning: failed to delete old featured image: $e');
        }
      }

      // Return the path, NOT the download URL
      return targetPath;
    } catch (e) {
      debugPrint('Error uploading featured image: $e');
      return _existingFeaturedImagePath; // Fallback to existing path on error
    }
  }

  /// Upload gallery images to Firebase Storage and return a list of **Storage Paths**
  Future<List<String>> _uploadGalleryImages(String spotId) async {
    List<String> uploadedPaths = [];
    // The gallery base path remains correct: gallery/{spotId}/
    final galleryBasePath = 'gallery/$spotId';

    // 1. Upload new images
    for (var imageFile in _newImages) {
      try {
        final fileName = '${DateTime.now().millisecondsSinceEpoch}.jpg';
        final targetPath = '$galleryBasePath/$fileName';
        final imageRef = _storage.ref().child(targetPath);

        await imageRef.putFile(imageFile);
        uploadedPaths.add(targetPath); // Add the path
      } catch (e) {
        debugPrint('Error uploading gallery image: $e');
      }
    }

    // 2. Add back existing (non-deleted) image paths
    uploadedPaths.addAll(_existingImagePaths);

    // 3. Delete removed original images from storage using their paths
    final removed = _originalImagePaths
        .where((p) => !_existingImagePaths.contains(p))
        .toList();
    for (final path in removed) {
      try {
        final ref = _storage.ref().child(path);
        await ref.delete();
      } catch (e) {
        debugPrint('Warning: failed to delete removed image $path: $e');
      }
    }

    return uploadedPaths;
  }

  Future<void> _saveSpot() async {
    if (!_formKey.currentState!.validate()) return;

    final String spotId;
    if (widget.action == SpotAction.add) {
      if (_idController.text.trim().isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('❌ Spot ID is required for a new spot.')),
          );
        }
        return;
      }
      spotId = _idController.text.trim();
    } else {
      spotId = widget.spotDoc?.id ?? widget.spotId ?? _idController.text.trim();
    }

    if (spotId.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('❌ Cannot save: Spot ID is missing.')),
        );
      }
      return;
    }

    setState(() => _isLoading = true);

    try {
      final latVal =
          double.tryParse(_latController.text) ?? _selectedLocation.latitude;
      final lngVal =
          double.tryParse(_lngController.text) ?? _selectedLocation.longitude;

      _selectedLocation = LatLng(latVal, lngVal);

      // Upload featured image and get the PATH
      final featuredImagePath = await _uploadFeaturedImage(spotId);

      // Upload gallery images and get the list of PATHS
      final galleryImagePaths = await _uploadGalleryImages(spotId);

      final spotData = {
        'name': _nameController.text.trim(),
        'category': _selectedCategory,
        'desc': _descriptionController.text.trim(),
        'lat': latVal,
        'lng': lngVal,
        'image': featuredImagePath, // Now storing the PATH
        'imageUrls': galleryImagePaths, // Now storing the PATHS
        if (widget.action == SpotAction.add) 'likes': 0,
        if (widget.action == SpotAction.add) 'viewsCount': 0,
      };

      if (widget.action == SpotAction.add) {
        // Use the manually entered spotId as the document ID
        await _firestore.collection('spots').doc(spotId).set(spotData);
      } else {
        await _firestore.collection('spots').doc(spotId).update(spotData);
      }

      if (mounted) {
        final actionText =
            widget.action == SpotAction.add ? 'added' : 'updated';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(
                  '✅ Tourist spot ${spotData['name']} $actionText successfully!')),
        );
        Navigator.of(context).pop();
      }
    } on FirebaseException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('❌ Firestore Error saving spot: ${e.message}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ Error saving spot: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _featuredImagePreview() {
    final imagePath = _newFeaturedImage != null
        ? null
        : _existingFeaturedImagePath; // Only use path if no new file is pending

    if (_newFeaturedImage != null) {
      // New image selected (from file)
      return Image.file(
        _newFeaturedImage!,
        width: double.infinity,
        height: 200,
        fit: BoxFit.cover,
      );
    } else if (imagePath != null && imagePath.isNotEmpty) {
      // Existing image path - must fetch URL asynchronously
      return FutureBuilder<String?>(
        future: _getDownloadUrlFromPath(imagePath),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Container(
              width: double.infinity,
              height: 200,
              color: Colors.grey[200],
              child: const Center(
                  child: CircularProgressIndicator(strokeWidth: 2)),
            );
          }
          if (snapshot.hasError || snapshot.data == null) {
            return Container(
              width: double.infinity,
              height: 200,
              color: Colors.red[100],
              child:
                  Center(child: Text('Image Load Failed (Path: $imagePath)')),
            );
          }

          return Image.network(
            snapshot.data!,
            width: double.infinity,
            height: 200,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, loadingProgress) {
              if (loadingProgress == null) return child;
              return Container(
                width: double.infinity,
                height: 200,
                color: Colors.grey[200],
                child: const Center(
                    child: CircularProgressIndicator(strokeWidth: 2)),
              );
            },
          );
        },
      );
    } else {
      // Placeholder when no image is selected
      return Container(
        width: double.infinity,
        height: 200,
        color: Colors.grey[300],
        child: const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.photo, size: 50, color: Colors.grey),
              Text('No Featured Image Selected',
                  style: TextStyle(color: Colors.grey)),
            ],
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.action == SpotAction.add
        ? 'Add New Tourist Spot'
        : 'Edit Spot: ${_nameController.text.isEmpty ? '...' : _nameController.text}';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _isLoading && _categories.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // --- ID Field ---
                    TextFormField(
                      controller: _idController,
                      decoration: const InputDecoration(
                          labelText: 'Spot ID (Unique Identifier)'),
                      readOnly: widget.action == SpotAction.edit,
                      validator: (v) => v!.isEmpty ? 'ID is required' : null,
                    ),
                    const SizedBox(height: 16),

                    // --- Name Field ---
                    TextFormField(
                      controller: _nameController,
                      decoration: const InputDecoration(labelText: 'Spot Name'),
                      validator: (v) => v!.isEmpty ? 'Name is required' : null,
                    ),
                    const SizedBox(height: 16),

                    // --- Category Dropdown ---
                    DropdownButtonFormField<String>(
                      value: _selectedCategory,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: _categories.isNotEmpty
                          ? _categories.map((String category) {
                              return DropdownMenuItem<String>(
                                value: category,
                                child: Text(category),
                              );
                            }).toList()
                          : [
                              DropdownMenuItem(
                                  value: _selectedCategory,
                                  child: Text(
                                      _selectedCategory ?? 'Uncategorized'))
                            ],
                      onChanged: (String? newValue) {
                        setState(() {
                          _selectedCategory = newValue;
                        });
                      },
                      validator: (v) => v == null || v.isEmpty
                          ? 'Category is required'
                          : null,
                    ),
                    const SizedBox(height: 16),

                    // --- Description Field ---
                    TextFormField(
                      controller: _descriptionController,
                      decoration:
                          const InputDecoration(labelText: 'Description'),
                      maxLines: 4,
                      validator: (v) =>
                          v!.isEmpty ? 'Description is required' : null,
                    ),
                    const SizedBox(height: 24),

                    // --- Featured Image Management ---
                    const Text('Featured Image (Will be Cropped to 4:3 Ratio)',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),

                    // Featured Image Display
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child:
                              _featuredImagePreview(), // Use the updated method
                        ),
                        if (_newFeaturedImage != null ||
                            _existingFeaturedImagePath != null)
                          Positioned(
                            top: 8,
                            right: 8,
                            child: IconButton(
                              icon: const Icon(Icons.delete_forever,
                                  color: Colors.red, size: 24),
                              onPressed: _removeFeaturedImage,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    ElevatedButton.icon(
                      onPressed: _pickFeaturedImage,
                      icon: const Icon(Icons.crop_original),
                      label: Text((_newFeaturedImage != null ||
                              _existingFeaturedImagePath != null)
                          ? 'Change & Crop Featured Image (4:3)'
                          : 'Select & Crop Featured Image (4:3)'),
                    ),
                    const SizedBox(height: 24),

                    // --- Gallery Images Management ---
                    const Text(
                        'Gallery Images (Will be Cropped to Square 1:1 Ratio)',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),

                    // Existing Gallery Images (Updated to use path)
                    if (_existingImagePaths.isNotEmpty) ...[
                      const Text('Existing Gallery Images:',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _existingImagePaths.map((path) {
                          return _ImagePreview(
                            imagePath: path, // Pass the path
                            onDelete: () => _removeExistingGalleryImage(path),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // New Gallery Images
                    if (_newImages.isNotEmpty) ...[
                      const Text('New Gallery Images to Upload:',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _newImages.map((file) {
                          return _ImageFilePreview(
                            file: file,
                            onDelete: () => _removeNewGalleryImage(file),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                    ],

                    ElevatedButton.icon(
                      onPressed: _pickGalleryImage,
                      icon: const Icon(Icons.crop_square),
                      label: const Text('Add & Crop Gallery Image (1:1)'),
                    ),
                    const SizedBox(height: 24),

                    // --- Location Management ---
                    const Text(
                        'Location Coordinates (Tap Map or Type Manually)',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),

                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _latController,
                            decoration:
                                const InputDecoration(labelText: 'Latitude'),
                            keyboardType: TextInputType.number,
                            validator: (v) =>
                                v!.isEmpty ? 'Lat is required' : null,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: TextFormField(
                            controller: _lngController,
                            decoration:
                                const InputDecoration(labelText: 'Longitude'),
                            keyboardType: TextInputType.number,
                            validator: (v) =>
                                v!.isEmpty ? 'Lng is required' : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    SizedBox(
                      height: 350,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: GoogleMap(
                          initialCameraPosition: CameraPosition(
                              target: _selectedLocation, zoom: 15.0),
                          onMapCreated: (controller) {
                            _mapController = controller;
                            controller.animateCamera(
                                CameraUpdate.newLatLng(_selectedLocation));
                          },
                          onTap: (pos) => _onMapTap(pos),
                          markers: _markers,
                          myLocationButtonEnabled: false,
                          zoomControlsEnabled: true,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                        'Selected: ${_selectedLocation.latitude.toStringAsFixed(6)}, ${_selectedLocation.longitude.toStringAsFixed(6)}'),
                    const SizedBox(height: 24),

                    // --- Save Button ---
                    ElevatedButton(
                      onPressed: _isLoading ? null : _saveSpot,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 50),
                        backgroundColor: Theme.of(context).primaryColor,
                        foregroundColor: Colors.white,
                      ),
                      child: _isLoading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : Text(widget.action == SpotAction.add
                              ? 'Save New Spot'
                              : 'Update Spot'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

// Updated _ImagePreview to use imagePath instead of URL
class _ImagePreview extends StatelessWidget {
  final String imagePath;
  final VoidCallback onDelete;

  const _ImagePreview({required this.imagePath, required this.onDelete});

  // Helper function to get URL for display
  Future<String?> _getDownloadUrl(String path) async {
    try {
      final ref = FirebaseStorage.instance.ref().child(path);
      return await ref.getDownloadURL();
    } catch (e) {
      debugPrint('Warning: failed to fetch URL for path $path: $e');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        FutureBuilder<String?>(
          future: _getDownloadUrl(imagePath),
          builder: (context, snapshot) {
            Widget imageWidget;
            if (snapshot.connectionState == ConnectionState.waiting) {
              imageWidget = Container(
                width: 80,
                height: 80,
                color: Colors.grey[200],
                child: const Center(
                    child: CircularProgressIndicator(strokeWidth: 2)),
              );
            } else if (snapshot.hasError || snapshot.data == null) {
              imageWidget = Container(
                width: 80,
                height: 80,
                color: Colors.red[100],
                child: const Center(
                    child:
                        Icon(Icons.error_outline, color: Colors.red, size: 30)),
              );
            } else {
              imageWidget = Image.network(
                snapshot.data!,
                width: 80,
                height: 80,
                fit: BoxFit.cover,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Container(
                    width: 80,
                    height: 80,
                    color: Colors.grey[200],
                    child: const Center(
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  );
                },
              );
            }

            return ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: imageWidget,
            );
          },
        ),
        Positioned(
          top: -10,
          right: -10,
          child: IconButton(
            icon: const Icon(Icons.delete_forever, color: Colors.red, size: 20),
            onPressed: onDelete,
          ),
        ),
      ],
    );
  }
}

class _ImageFilePreview extends StatelessWidget {
  final File file;
  final VoidCallback onDelete;

  const _ImageFilePreview({required this.file, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.file(
            file,
            width: 80,
            height: 80,
            fit: BoxFit.cover,
          ),
        ),
        Positioned(
          top: -10,
          right: -10,
          child: IconButton(
            icon: const Icon(Icons.delete_forever, color: Colors.red, size: 20),
            onPressed: onDelete,
          ),
        ),
      ],
    );
  }
}

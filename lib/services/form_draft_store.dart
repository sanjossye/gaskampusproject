import 'package:latlong2/latlong.dart';

class RideOrderDraft {
  final String pickupAddress;
  final LatLng? pickupPos;
  final bool isManualPickup;
  final String destAddress;
  final LatLng? destPos;
  final int selectedService;
  final int selectedPayment;
  final String driverNote;
  final String? selectedVoucherId;
  final String? selectedVoucherTitle;
  final int voucherDiscount;
  final String? otherPassengerInfo;
  final String? scheduledTimeLabel;

  const RideOrderDraft({
    this.pickupAddress = '',
    this.pickupPos,
    this.isManualPickup = false,
    this.destAddress = '',
    this.destPos,
    this.selectedService = 0,
    this.selectedPayment = 0,
    this.driverNote = '',
    this.selectedVoucherId,
    this.selectedVoucherTitle,
    this.voucherDiscount = 0,
    this.otherPassengerInfo,
    this.scheduledTimeLabel,
  });
}

class ServiceOrderDraft {
  final String items;
  final String vendor;
  final String origin;
  final String destination;
  final String note;
  final LatLng? originPos;
  final LatLng? destPos;
  final int selectedPayment;

  const ServiceOrderDraft({
    this.items = '',
    this.vendor = '',
    this.origin = '',
    this.destination = '',
    this.note = '',
    this.originPos,
    this.destPos,
    this.selectedPayment = 0,
  });
}

/// Penyimpanan draft input sementara per-user (`uid`) agar teks/pin yang sudah diisi
/// tidak hilang saat user berpindah halaman atau tab, dan otomatis dibersihkan saat
/// pesanan dikirim atau saat logout/ganti akun.
class FormDraftStore {
  static String? _ownerUid;
  static RideOrderDraft? _rideDraft;
  static final Map<String, ServiceOrderDraft> _serviceDrafts = {};

  static void ensureOwner(String? uid) {
    if (uid == null || uid.isEmpty) {
      clearAll();
      return;
    }
    if (_ownerUid != null && _ownerUid != uid) {
      _rideDraft = null;
      _serviceDrafts.clear();
    }
    _ownerUid = uid;
  }

  static RideOrderDraft? getRideDraft(String? uid) {
    ensureOwner(uid);
    return _rideDraft;
  }

  static void saveRideDraft(String? uid, RideOrderDraft draft) {
    ensureOwner(uid);
    _rideDraft = draft;
  }

  static void clearRideDraft() {
    _rideDraft = null;
  }

  static ServiceOrderDraft? getServiceDraft(String? uid, String serviceType) {
    ensureOwner(uid);
    return _serviceDrafts[serviceType];
  }

  static void saveServiceDraft(
    String? uid,
    String serviceType,
    ServiceOrderDraft draft,
  ) {
    ensureOwner(uid);
    _serviceDrafts[serviceType] = draft;
  }

  static void clearServiceDraft(String serviceType) {
    _serviceDrafts.remove(serviceType);
  }

  static void clearAll() {
    _ownerUid = null;
    _rideDraft = null;
    _serviceDrafts.clear();
  }
}

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:alcheringa/Common/resource.dart';
import 'package:alcheringa/Model/notification_model.dart';
import 'package:alcheringa/Model/orders.dart';
import 'package:alcheringa/Model/pass_model.dart';
import 'package:alcheringa/Model/sponsors_model.dart';
import 'package:alcheringa/Model/stall_model.dart';
import 'package:alcheringa/Model/utility_model.dart';
import 'package:alcheringa/Model/venue_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:gsheets/gsheets.dart' as gsheet;
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:shared_preferences/shared_preferences.dart';

import '../Common/globals.dart';
import '../provider/cart_provider.dart';
import 'cart_model.dart';
import 'eventdetail.dart';
import 'informal_model.dart';
import 'merchModel.dart';
import 'own_time.dart';

final credentials = r'''
  ''';
String sheetid = '';
var GsheetController;
final gsheetinit = gsheet.GSheets(credentials);
gsheet.Worksheet? gsheetCrudUserDetails;

class ViewModelMain extends ChangeNotifier {
  List<EventDetail> _allEvents = [];
  List<NotificationModel> allNotification = [];

  List<EventDetail> get allEvents => _allEvents;
  List<EventDetail> liveEvents = [];
  List<EventDetail> upcomingEventsLiveState = [];
  List<EventDetail> featuredEventsWithLive = [];
  List<UtilityModel> utilityList = [];
  List<MerchModel> merchMerch = [];
  List<InformalModel> informalList = [];
  List<String> interestList = [];
  List<StallModel> stallList = [];
  List<VenueModel> venuesList = [];
  List<PassModel> passList = [];
  List<MyOrder> orderDetails = [];
  List<sponsorModel> allsponsors = [];
  List<sponsorModel> listViewSponsors = [];
  List<sponsorModel> gridViewSponsors = [];
  Map<String, Map<String, List<EventDetail>>> eventsByDayAndVenue = {};
  Uint8List? cachedKey;

  // Constants
  static const int ITERATION_COUNT = 65535;
  static const int KEY_LENGTH = 256; // Key length in bits
  static const int SALT_LENGTH = 16; // Salt length in bytes
  static const int IV_LENGTH = 12; // IV length in bytes
  static const int TAG_LENGTH = 16; // Tag length in bytes

  OwnTime crntTime = OwnTime(date: 0, hours: 0, min: 0);

  //
  Future<List<EventDetail>> getAllEvents() async {
    try {
      List<EventDetail> list = [];
      final ref = await db.collection('AllEvents2025').get().then((querySnapshot) {
        for (var evnts in querySnapshot.docs) {
          var event = EventDetail.fromMap(evnts.data());
          list.add(event);
        }
      });
      _allEvents = list;
    } catch (e) {
      print('Unable to fetch: $e');
    }
    return _allEvents;
  }

  Future<List<String>> getInterests(String email) async {
    try {
      final doc = await db.collection('USERS').doc(email).collection("interests").doc("interests").get();

      if (doc.exists) {
        interestList = List<String>.from(doc.data()?['interests'] ?? []);
        return interestList;
      } else {
        print("Document does not exist");
        return [];
      }
    } catch (e) {
      print("Error in getInterests() function: $e");
      return [];
    }
  }

/* Future<int> */
  Future<int?> getShippingPrice() async {
    try {
      final doc = await db.collection('Constants').doc('Merch').get();
      // print(doc['shipping']);
      return int.parse(doc['shipping']);
    } catch (e) {
      print("error in getShippingPrice() ${e.toString()}");
      return null;
    }
  }

/* Future<String?> getProfilePictureUrl(String email) async {
  try {
    final ref = FirebaseStorage.instance.ref().child('Users/$email');
    String url = await ref.getDownloadURL();
    print('Profile picture URL fetched successfully: $url');
    return url;
  } catch (e) {
    print('Error fetching profile picture URL: $e');
    return null; // Return null in case of an error
  }
} */

  void checkLive() async {
    while (true) {
      DateTime now = DateTime.now();
      crntTime = OwnTime(date: now.day, hours: now.hour, min: now.minute);

      liveEvents.clear();
      for (var data in allEvents) {
        int currentTimeMinutes = crntTime.toMinutes();
        int eventStartMinutes = data.starttime.toMinutes();
        int eventEndMinutes = eventStartMinutes + data.durationInMin;

        bool isLive = (now.year == 2025) &&
            (now.month == DateTime.march) &&
            (currentTimeMinutes >= eventStartMinutes && currentTimeMinutes <= eventEndMinutes);

        // Logging
        print('Current Time: $now');
        print('Event: ${data.descriptionEvent} Start: ${data.starttime} End: ${data.starttime} Is Live: $isLive');

        if (isLive) {
          liveEvents.add(data);
        }
      }

      // Remove past events from upcoming events
      upcomingEventsLiveState = allEvents.where((data) {
        int currentTimeMinutes = crntTime.toMinutes();
        int eventStartMinutes = data.starttime.toMinutes();
        return currentTimeMinutes < eventStartMinutes;
      }).toList();

      // Sort upcoming events based on their start time
      upcomingEventsLiveState.sort((a, b) {
        return a.starttime.toMinutes().compareTo(b.starttime.toMinutes());
      });
      // Logging live events and upcoming events
      print('Live Events: ${liveEvents.length}');
      print('Upcoming Events: ${upcomingEventsLiveState.length}');

      notifyListeners();
      await Future.delayed(Duration(seconds: 10)); // Check every 10 seconds
    }
  }

  Future<List<MerchModel>> getMerchMerch() async {
    try {
      QuerySnapshot merchSnapshot = await db.collection('Merch2025').get();

      merchMerch.clear(); // Clear the existing list before adding new items

      for (var document in merchSnapshot.docs) {
        // Convert Firestore document to MerchModel object and add to list
        merchMerch.add(MerchModel.fromMap(document.data() as Map<String, dynamic>));
      }

      notifyListeners(); // Notify listeners to update UI if necessary
    } catch (e) {
      print("Error fetching merch: $e");
    }

    return merchMerch;
  }

  Future<List<EventDetail>> getFeaturedEvents() async {
    try {
      // Fetch events from the Firestore collection 'Featured_Events'
      QuerySnapshot eventsSnapshot = await db.collection('FeaturedEvents2025').get();

      // Clear the existing list
      featuredEventsWithLive.clear();

      // Loop through each event and add to the list
      for (var event in eventsSnapshot.docs) {
        featuredEventsWithLive.add(
          EventDetail.fromMap(event.data() as Map<String, dynamic>),
        );
      }

      // Notify listeners that the data has been updated
      notifyListeners();
      print("Events fetched successfully: $featuredEventsWithLive");
    } catch (e) {
      print("Error fetching events: $e");
    }

    return featuredEventsWithLive;
  }

  // Future<void> fetchLocalDbAndUpdateOwnEvent(
  //     ScheduleDatabase scheduleDatabase) async {
  //   // Fetch event list from the local database
  //   var eventList = await scheduleDatabase.getSchedule();
  //   // Update the own events
  //   ownEventsWithLive.value = eventList;
  //   notifyListeners();
  // }

  Future<List<UtilityModel>> getUtilities() async {
    try {
      QuerySnapshot utilitiesSnapshot = await db.collection('Utilities').get();
      // Print the number of documents fetched
      print("Number of utility documents fetched: ${utilitiesSnapshot.docs.length}");

      utilityList.clear();
      for (var utlt in utilitiesSnapshot.docs) {
        utilityList.add(UtilityModel.fromMap(utlt.data() as Map<String, dynamic>));
      }
      print("Utilities fetched successfully. Total items: ${utilityList.length}");
      notifyListeners();
    } catch (e) {
      print('Error fetching utilities: $e');
    }
    return utilityList;
  }

  // Fetch Informals
  Future<List<InformalModel>> getInformals() async {
    try {
      QuerySnapshot informalsSnapshot = await db.collection('Informals2025').get();
      informalList.clear();
      for (var doc in informalsSnapshot.docs) {
        informalList.add(InformalModel.fromMap(doc.data() as Map<String, dynamic>));
      }
      print('Total informals added: ${informalList.length}');
    } catch (e) {
      print('Error fetching informals: $e');
    }
    return informalList;
  }

  // Fetch Stalls
  Future<List<StallModel>> getStalls() async {
    try {
      QuerySnapshot stallsSnapshot = await db.collection('Stalls2025').get();
      stallList.clear();
      print("Fetching stalls...");

      for (var doc in stallsSnapshot.docs) {
        var stall = StallModel.fromMap(doc.data() as Map<String, dynamic>);

        // Add each stall to the list
        stallList.add(stall);

        // Print each stall's details (or use stall.toString() if the model has a custom toString method)
        print('Stall added: $stall');
      }

      print('Total stalls added: ${stallList.length}');
    } catch (e) {
      print('Error fetching stalls: $e');
    }

    return stallList;
  }

  Future<List<VenueModel>> getVenues() async {
    try {
      QuerySnapshot allVenues = await db.collection('Venues2025').get();
      venuesList.clear();
      for (var venue in allVenues.docs) {
        var data = venue.data() as Map<String, dynamic>;
        venuesList.add(VenueModel.fromMap(data));
      }
      print('Total venues added: ${venuesList.length}');
    } catch (e) {
      print("Failed to fetch venues: $e");
    }

    return venuesList;
  }

  // Future<void> getPass() async {
  //   final firebaseAuth = FirebaseAuth.instance;
  //   final email = firebaseAuth.currentUser?.email;
  //
  //   if (email == null) {
  //     print("No user logged in");
  //     return;
  //   }
  //
  //   final url = Uri.parse('');
  //
  //   try {
  //     final response = await http.post(
  //       url,
  //       body: {'email': email},
  //     );
  //
  //     if (response.statusCode == 200) {
  //       try {
  //         final decrypted = GCM.decrypt(response.body, 'your_encryption_key');
  //         final List<dynamic> peopleJson = json.decode(decrypted);
  //         final people = peopleJson.map((json) => PassModel.fromJson(json))
  //             .toList();
  //
  //         setState(() {
  //           passList.addAll(people);
  //         });
  //       } catch (e) {
  //         print("Decryption error: $e");
  //       }
  //     } else {
  //       print("Response failed with status code: ${response.statusCode}");
  //     }
  //   } catch (e) {
  //     print("Network request failed: $e");
  //   }
  // }

  Future<List<PassModel>> getPass() async {
    final User? currentUser = auth.currentUser;
    final prefs = await SharedPreferences.getInstance();
    final String email = prefs.getString('email') ?? '';

    final String baseUrl = "";
    print("Fetching data for email: $email");

    try {
      final response = await http.get(Uri.parse('$baseUrl/fetchuser?email=$email'));

      if (response.statusCode == 200) {
        print("Response successful: ${response.body}");

        final List<dynamic> users = jsonDecode(response.body)['users'];

        final decryptedMessages = await Future.wait(users.map((user) async {
          final encryptedMessage = user['encrypted_message'];
          try {
            return await decryptInIsolate(encryptedMessage);
          } catch (e) {
            print("Decryption error for message: $encryptedMessage, Error: ${e.toString()}");
            return null;
          }
        }));

        // Filter out failed decryptions and create PassModel objects
        final _passList =
            decryptedMessages.where((decryptedMessage) => decryptedMessage != null).map((decryptedMessage) {
          final decryptedJson = jsonDecode(decryptedMessage!!);
          return PassModel.fromJson(decryptedJson);
        }).toList();

        print("Pass list populated: $_passList");
        passList = _passList;
        await savePassListToSharedPreferences(passList);
        return _passList;
      } else {
        print("Failed to fetch data: ${response.statusCode}");
      }
    } catch (e) {
      print("Request failed: $e");
    }
    return [];
  }

  Future<String> decryptInIsolate(String encryptedMessage) async {
    return await compute(decrypt, encryptedMessage);
  }

  String decrypt(String cipherMessage) {
    final String password = utf8.decode(base64.decode(''));

    try {
      // Decode Base64
      final Uint8List decodedCipherBytes = base64.decode(cipherMessage);

      // Extract components using views for efficiency
      final Uint8List salt = Uint8List.view(
        decodedCipherBytes.buffer,
        0,
        SALT_LENGTH,
      );
      final Uint8List iv = Uint8List.view(
        decodedCipherBytes.buffer,
        SALT_LENGTH,
        IV_LENGTH,
      );
      final int encryptedMessageLength = decodedCipherBytes.length - SALT_LENGTH - IV_LENGTH - TAG_LENGTH;
      final Uint8List encryptedMessageBytes = Uint8List.view(
        decodedCipherBytes.buffer,
        SALT_LENGTH + IV_LENGTH,
        encryptedMessageLength,
      );
      final Uint8List tag = Uint8List.view(
        decodedCipherBytes.buffer,
        decodedCipherBytes.length - TAG_LENGTH,
        TAG_LENGTH,
      );

      // Derive the key
      final Uint8List secretKey = _getSecretKey(password, salt);

      final pc.GCMBlockCipher cipher = pc.GCMBlockCipher(pc.AESEngine());
      final pc.AEADParameters params = pc.AEADParameters(
        pc.KeyParameter(secretKey),
        TAG_LENGTH * 8,
        iv,
        Uint8List(0),
      );

      cipher.init(false, params);

      final Uint8List decryptedBytes = cipher.process(Uint8List.fromList(encryptedMessageBytes + tag));
      return utf8.decode(decryptedBytes);
    } catch (e) {
      throw Exception("Decryption failed: ${e.toString()}");
    }
  }

  Uint8List _getSecretKey(String password, Uint8List salt) {
    if (cachedKey != null) return cachedKey!;

    final pc.PBKDF2KeyDerivator derivator = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA512Digest(), 128));
    final pc.Pbkdf2Parameters params = pc.Pbkdf2Parameters(
      salt,
      ITERATION_COUNT,
      KEY_LENGTH ~/ 8,
    );

    derivator.init(params);
    cachedKey = derivator.process(Uint8List.fromList(utf8.encode(password)));
    return cachedKey!;
  }

  Future<void> savePassListToSharedPreferences(List<PassModel> passList) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> jsonList = passList.map((pass) => jsonEncode(pass.toJson())).toList();
    await prefs.setStringList('passList', jsonList);
    print("Pass list saved to SharedPreferences.");
  }

  Future<List<PassModel>> getPassListFromSharedPreferences() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String>? jsonList = prefs.getStringList('passList');

    if (jsonList != null) {
      return jsonList.map((jsonString) => PassModel.fromJson(jsonDecode(jsonString))).toList();
    } else {
      return [];
    }
  }

  Future<List<NotificationModel>> getAllNotifications() async {
    try {
      QuerySnapshot NotificationSnapShot = await db.collection("Notifications").get();
      print("no. of notification ${NotificationSnapShot.docs.length}");
      allNotification.clear();

      for (var notification in NotificationSnapShot.docs) {
        allNotification.add(NotificationModel.fromMap(notification.data() as Map<String, dynamic>));
      }
      notifyListeners();
    } catch (e) {
      print("Error in Notifications fetching: $e");
    }
    return allNotification;
  }

  Future<List<sponsorModel>> getsponsors() async {
    try {
      QuerySnapshot sponsorSnapShot = await db.collection("Sponsors2025").get();
      print("no. of sponsors ${sponsorSnapShot.docs.length}");
      allsponsors.clear();
      for (var sponsor in sponsorSnapShot.docs) {
        allsponsors.add(sponsorModel.fromMap(sponsor.data() as Map<String, dynamic>));
      }
      notifyListeners();
    } catch (e) {
      print("Error in sponsor fetching: $e");
    }
    return allsponsors;
  }

  Future<List<MyOrder>> getOrderDetails() async {
    try {
      final User? currentUser = auth.currentUser;
      final String email = await viewModelMain.getValue('email');

      if (email.isEmpty) {
        print("No user logged in or email is missing.");
        return [];
      }

      QuerySnapshot<Map<String, dynamic>> ordersSnapshot =
          await db.collection('USERS').doc(email).collection('ORDERS').get();

      if (ordersSnapshot.docs.isEmpty) {
        print("No orders found for user: $email");
        return [];
      }

      orderDetails.clear();
      for (var doc in ordersSnapshot.docs) {
        Map<String, dynamic>? data = doc.data();

        if (data != null && data.containsKey('orders')) {
          List<dynamic> ordersArray = data['orders'] ?? [];

          // Convert each order in the array to a MyOrder object
          ordersArray.forEach((order) {
            orderDetails.add(MyOrder.fromMap(order as Map<String, dynamic>));
          });
        }
      }

      // Notify listeners to update the UI
      notifyListeners();

      print("Fetched ${orderDetails.length} orders for user: $email");
    } catch (e) {
      print("Error fetching order details: $e");
    }

    return orderDetails;
  }

  Future<String> getValue(String key) async {
    final pref = await SharedPreferences.getInstance();
    return pref.getString(key) ?? "";
  }

  Future<bool> requestLocationPermission() async {
    var status = await Permission.location.request();
    if (status.isGranted) {
      print('Location permission granted');
      return true;
    } else if (status.isPermanentlyDenied) {
      print('Location permission permanently denied. Redirecting to settings...');
      await openAppSettings();
      return false;
    } else {
      print('Location permission denied');
      return false;
    }
  }

  Future<void> requestNotificationPermission() async {
    var status = await Permission.notification.request();
    if (status.isGranted) {
      print('Notification permission granted');
    } else if (status.isPermanentlyDenied) {
      print('Notification permission permanently denied. Redirecting to settings...');
      await openAppSettings();
    } else {
      print('Notification permission denied');
    }
  }

  Future<void> requestCallerPermission() async {
    var status = await Permission.phone.request();
    if (status.isGranted) {
      print('Calling permission granted');
    } else if (status.isPermanentlyDenied) {
      print('Calling permission permanently denied. Redirecting to settings...');
      await openAppSettings();
    } else {
      print('Calling permission denied');
    }
  }

  Future<Uint8List> getBytesFromAsset(String path, int width) async {
    final ByteData data = await rootBundle.load(path);
    final ui.Codec codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(),
      targetWidth: width,
    );
    final ui.FrameInfo fi = await codec.getNextFrame();
    final Uint8List bytes = (await fi.image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!
        .buffer
        .asUint8List();
    return bytes;
  }

  Future<void> addOrderToFirebase(List<CartModel> orderList, String orderID, String userName, String userPhone, String userRoad,
      String userState, String userCity, String userPinCode, BuildContext context, Function(bool) onLoading) async {
    onLoading(true);
    String? email = await viewModelMain.getValue('email');
    String id = db.collection("USERS").doc().id;

    Map<String, dynamic> data = {};
    List<Map<String, dynamic>> list = [];

    for (var order in orderList) {
      Map<String, dynamic> map = {
        "Name": order.name,
        "Count": order.count,
        "Price": order.price,
        "Size": order.size,
        "Type": order.type,
        "isDelivered": false,
        "image": order.imageUrl,
        "Timestamp": DateTime.now(),
      };
      list.add(map);
    }

    data["orders"] = list;
    data["Name"] = userName;
    data["Phone"] = userPhone;
    data["Area"] = userRoad;
    data["Order ID"] = orderID;
    data["State"] = userState;
    data["City"] = userCity;
    data["Pincode"] = userPinCode;
    data["Method"] = "Online Payment";

    if (email != null) {
      db.collection("USERS").doc(email).collection("ORDERS").doc(id).set(data).then((value) {
        db.collection("ORDERS").doc(id).set(data).then((value) {
          addToExcel(data);
        }).catchError((error) {
          showMessage('Some error occurred while placing your orders, try again!', context);
        });
      }).catchError((error) {
        showMessage('Some error occurred while placing your orders, try again!', context);
      });
    } else {
      showMessage('Some error occurred while placing your orders, try again!', context);
    }
    print('Order uploaded');
    onLoading(false);
  }

  Future<void> addToExcel(Map<String, dynamic> data) async {
    String orderId = data['Order ID'];
    String userName = data['Name'];
    String PhoneNumber = data['Phone'];
    String Address = data['Area'];
    String State = data['State'];
    String City = data['City'];
    String Pincode = data['Pincode'];
    for(Map order in data['orders']) {
      Map<String, dynamic> map = {};
      map['OrderID'] = orderId;
      map['Name'] = userName;
      map['Phone Number'] = PhoneNumber;
      map['Address'] = Address;
      map['City'] = City;
      map['State'] = State;
      map['Pincode'] = Pincode;
      map['Merch Name'] = order['Name'];
      map['Quantity'] = order['Count'];
      map['Size'] = order['Size'];
      map['Type'] = order['Type'];
      map['TimeStamp'] = order['Timestamp'].toString();
      await gsheetCrudUserDetails?.values.map.appendRow(map);
      CartProvider().clearCart();
      print('Uploaded');
    }

  }


  Future<void> Gsheetinit() async {
    GsheetController = await gsheetinit.spreadsheet(sheetid);
    gsheetCrudUserDetails = await GsheetController.worksheetByTitle('Merch');
  }

}

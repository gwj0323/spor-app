import 'dart:convert';
import 'dart:io';

/// Loads a recorded Rejseplanen API 2.0 response from test/fixtures/rejseplanen.
String fixtureBody(String name) => File('test/fixtures/rejseplanen/$name').readAsStringSync();

dynamic fixtureJson(String name) => jsonDecode(fixtureBody(name));

class AppUser {
  const AppUser({
    required this.email,
    required this.displayName,
  });

  final String email;
  final String displayName;

  Map<String, dynamic> toJson() => {
        'email': email,
        'displayName': displayName,
      };

  factory AppUser.fromJson(Map<String, dynamic> json) {
    return AppUser(
      email: json['email'] as String,
      displayName: json['displayName'] as String,
    );
  }
}

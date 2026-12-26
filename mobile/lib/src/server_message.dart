const noConnection = 'Couldn\'t reach AnchorClub. Check your connection and try again.';

/// What to tell the member for a database error code. Unexpected ones never show the server's words.
String serverMessage(String? code, {String? notReady}) => switch (code) {
      // Table missing: the club hasn't run that database step yet.
      'PGRST205' || '42P01' => 'This isn\'t ready yet. The club still has to switch it on.',
      'PGRST202' || '42883' when notReady != null => notReady,
      '42501' => 'This isn\'t available to you right now.',
      _ => 'Something went wrong. Please try again.',
    };

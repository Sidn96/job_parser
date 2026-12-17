import '../models/profile.dart';

/// Profile seeded on first install. A starting point to edit in Settings,
/// not a guess at anyone's real skills.
const Profile starterProfile = Profile(
  skills: [
    SkillKeyword('Flutter', 10),
    SkillKeyword('Dart', 9),
    SkillKeyword('mobile', 5),
    SkillKeyword('Firebase', 4),
  ],
  negatives: [
    NegativeKeyword('intern', 30),
  ],
  synonyms: {
    'js': 'javascript',
    'ts': 'typescript',
    'k8s': 'kubernetes',
    'golang': 'go',
    'reactjs': 'react',
    'react.js': 'react',
    'node': 'node.js',
    'nodejs': 'node.js',
  },
);

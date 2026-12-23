import 'package:flutter/material.dart';
import '../models/registration_details.dart';
import '../services/registration_rules.dart';

// Registration form shared by the Readiness screen (English / Melayu) and
// the admin edit sheet (English). It holds the typed values, checks them
// and turns them into a RegistrationDetails object.

const Map<String, String> _genderMalay = {
  'Male': 'Lelaki',
  'Female': 'Perempuan',
};

const Map<String, String> _roleMalay = {
  'Father': 'Bapa',
  'Mother': 'Ibu',
  'Son': 'Anak lelaki',
  'Daughter': 'Anak perempuan',
  'Grandfather': 'Datuk',
  'Grandmother': 'Nenek',
  'Guardian': 'Penjaga',
  'Other': 'Lain-lain',
};

String genderLabel(String value, bool isMalay) =>
    isMalay ? (_genderMalay[value] ?? value) : value;

String roleLabel(String value, bool isMalay) =>
    isMalay ? (_roleMalay[value] ?? value) : value;

class RegistrationForm {
  final TextEditingController age = TextEditingController();
  final TextEditingController phone = TextEditingController();
  final TextEditingController emergencyName = TextEditingController();
  final TextEditingController emergencyPhone = TextEditingController();
  final TextEditingController conditions = TextEditingController();
  final TextEditingController allergies = TextEditingController();
  final TextEditingController medication = TextEditingController();
  final TextEditingController diet = TextEditingController();

  String gender = '';
  String role = '';
  String bloodType = 'Unknown';
  bool hasCondition = false;
  bool hasAllergy = false;
  bool takesMedication = false;
  bool oku = false;
  bool pregnant = false;
  bool infant = false;
  bool elderly = false;

  void dispose() {
    age.dispose();
    phone.dispose();
    emergencyName.dispose();
    emergencyPhone.dispose();
    conditions.dispose();
    allergies.dispose();
    medication.dispose();
    diet.dispose();
  }

  // Fills the form from saved details (used by the admin edit sheet)
  void load(RegistrationDetails d) {
    age.text = d.age == 0 ? '' : '${d.age}';
    gender = RegistrationRules.genders.contains(d.gender) ? d.gender : '';
    role = RegistrationRules.roles.contains(d.householdRole)
        ? d.householdRole
        : '';
    phone.text = d.phone;
    emergencyName.text = d.emergencyName;
    emergencyPhone.text = d.emergencyPhone;
    bloodType = RegistrationRules.bloodTypes.contains(d.bloodType)
        ? d.bloodType
        : 'Unknown';
    hasCondition = d.hasCondition;
    conditions.text = d.medicalConditions;
    hasAllergy = d.hasAllergy;
    allergies.text = d.drugAllergies;
    takesMedication = d.takesMedication;
    medication.text = d.currentMedication;
    diet.text = d.specialDiet;
    oku = d.specialOku;
    pregnant = d.specialPregnant;
    infant = d.specialInfant;
    elderly = d.specialElderly;
  }

  void clear() => load(const RegistrationDetails());

  RegistrationDetails toDetails() {
    return RegistrationDetails(
      age: int.tryParse(age.text.trim()) ?? 0,
      gender: gender,
      householdRole: role,
      phone: phone.text.trim(),
      emergencyName: emergencyName.text.trim(),
      emergencyPhone: emergencyPhone.text.trim(),
      bloodType: bloodType,
      medicalConditions: hasCondition ? conditions.text.trim() : '',
      drugAllergies: hasAllergy ? allergies.text.trim() : '',
      currentMedication: takesMedication ? medication.text.trim() : '',
      specialDiet: diet.text.trim(),
      specialOku: oku,
      specialPregnant: pregnant,
      specialInfant: infant,
      specialElderly: elderly,
    );
  }

  // Returns an error message, or null when everything is fine.
  // requireAll = false is used for old records (database version 2) that
  // have no details yet: filled-in values are still checked, but empty
  // ones are allowed.
  String? validate({required bool isMalay, bool requireAll = true}) {
    String t(String english, String malay) => isMalay ? malay : english;

    final ageText = age.text.trim();
    final ageValue = int.tryParse(ageText);
    if (ageText.isEmpty) {
      if (requireAll) {
        return t('Error: Please enter your age.',
            'Ralat: Sila masukkan umur anda.');
      }
    } else if (ageValue == null ||
        ageValue < RegistrationRules.minAge ||
        ageValue > RegistrationRules.maxAge) {
      return t(
          'Error: Age must be between ${RegistrationRules.minAge} and ${RegistrationRules.maxAge}.',
          'Ralat: Umur mestilah antara ${RegistrationRules.minAge} hingga ${RegistrationRules.maxAge}.');
    }

    if (requireAll && gender.isEmpty) {
      return t('Error: Please select your gender.',
          'Ralat: Sila pilih jantina anda.');
    }
    if (requireAll && role.isEmpty) {
      return t('Error: Please select your role in the household.',
          'Ralat: Sila pilih peranan anda dalam isi rumah.');
    }

    final ownPhone = phone.text.trim();
    if (ownPhone.isEmpty) {
      if (requireAll) {
        return t('Error: Please enter your phone number.',
            'Ralat: Sila masukkan nombor telefon anda.');
      }
    } else if (!RegistrationRules.isValidPhone(ownPhone)) {
      return t(
          'Error: Phone number is not valid (8 to 13 digits, for example 012-345 6789).',
          'Ralat: Nombor telefon tidak sah (8 hingga 13 digit, contoh 012-345 6789).');
    }

    final contactName = emergencyName.text.trim();
    final contactPhone = emergencyPhone.text.trim();
    if (requireAll && contactName.isEmpty) {
      return t('Error: Please enter the name of an emergency contact.',
          'Ralat: Sila masukkan nama kenalan kecemasan.');
    }
    if (requireAll && contactPhone.isEmpty) {
      return t('Error: Please enter the phone number of the emergency contact.',
          'Ralat: Sila masukkan nombor telefon kenalan kecemasan.');
    }
    if (contactPhone.isNotEmpty &&
        !RegistrationRules.isValidPhone(contactPhone)) {
      return t('Error: Emergency contact phone number is not valid.',
          'Ralat: Nombor telefon kenalan kecemasan tidak sah.');
    }
    if (ownPhone.isNotEmpty &&
        contactPhone.isNotEmpty &&
        RegistrationRules.samePhone(ownPhone, contactPhone)) {
      return t(
          'Error: The emergency contact must have a different number from yours.',
          'Ralat: Kenalan kecemasan mesti guna nombor yang berbeza daripada nombor anda.');
    }

    if (hasCondition && conditions.text.trim().isEmpty) {
      return t(
          'Error: Please write the medical condition, or switch it off.',
          'Ralat: Sila tulis penyakit anda, atau matikan pilihan itu.');
    }
    if (hasAllergy && allergies.text.trim().isEmpty) {
      return t('Error: Please write the drug allergy, or switch it off.',
          'Ralat: Sila tulis alahan ubat anda, atau matikan pilihan itu.');
    }
    if (takesMedication && medication.text.trim().isEmpty) {
      return t('Error: Please write the medication, or switch it off.',
          'Ralat: Sila tulis ubat yang diambil, atau matikan pilihan itu.');
    }

    final notes = [
      contactName,
      conditions.text,
      allergies.text,
      medication.text,
      diet.text,
    ];
    if (notes.any((text) => text.trim().length > RegistrationRules.maxNoteLength)) {
      return t(
          'Error: Each note can be at most ${RegistrationRules.maxNoteLength} characters.',
          'Ralat: Setiap nota paling banyak ${RegistrationRules.maxNoteLength} aksara.');
    }
    return null;
  }
}

// Small heading used to split a long form into parts
class FormSectionTitle extends StatelessWidget {
  final String text;
  final IconData icon;

  const FormSectionTitle({super.key, required this.text, required this.icon});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold, color: color),
            ),
          ),
        ],
      ),
    );
  }
}

// Age, gender, role in the household and phone number
class RegistrationPersonFields extends StatelessWidget {
  final RegistrationForm form;
  final bool isMalay;
  // Called after a dropdown changes, so the parent can rebuild
  final VoidCallback onChanged;

  const RegistrationPersonFields({
    super.key,
    required this.form,
    required this.isMalay,
    required this.onChanged,
  });

  String _t(String english, String malay) => isMalay ? malay : english;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: form.age,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: _t('Age', 'Umur'),
                  prefixIcon: const Icon(Icons.cake_outlined),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: DropdownButtonFormField<String>(
                key: ValueKey('gender-${form.gender}-$isMalay'),
                initialValue: form.gender.isEmpty ? null : form.gender,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: _t('Gender', 'Jantina'),
                  prefixIcon: const Icon(Icons.wc),
                  border: const OutlineInputBorder(),
                ),
                items: RegistrationRules.genders.map((value) {
                  return DropdownMenuItem<String>(
                    value: value,
                    child: Text(genderLabel(value, isMalay)),
                  );
                }).toList(),
                onChanged: (value) {
                  form.gender = value ?? '';
                  onChanged();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('role-${form.role}-$isMalay'),
          initialValue: form.role.isEmpty ? null : form.role,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: _t('Role in the household', 'Peranan dalam isi rumah'),
            prefixIcon: const Icon(Icons.family_restroom),
            border: const OutlineInputBorder(),
          ),
          items: RegistrationRules.roles.map((value) {
            return DropdownMenuItem<String>(
              value: value,
              child: Text(roleLabel(value, isMalay)),
            );
          }).toList(),
          onChanged: (value) {
            form.role = value ?? '';
            onChanged();
          },
        ),
        const SizedBox(height: 12),
        TextField(
          controller: form.phone,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: _t('Phone number', 'Nombor telefon'),
            hintText: '012-345 6789',
            prefixIcon: const Icon(Icons.phone_outlined),
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

// Household needs, health details and emergency contact
class RegistrationCareFields extends StatelessWidget {
  final RegistrationForm form;
  final bool isMalay;
  final VoidCallback onChanged;

  const RegistrationCareFields({
    super.key,
    required this.form,
    required this.isMalay,
    required this.onChanged,
  });

  String _t(String english, String malay) => isMalay ? malay : english;

  Widget _needChip(String label, bool selected, void Function(bool) assign) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (value) {
        assign(value);
        onChanged();
      },
    );
  }

  // Yes / no switch. A text box appears when it is switched on.
  Widget _toggleField({
    required String title,
    required String hint,
    required bool value,
    required void Function(bool) assign,
    required TextEditingController controller,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          value: value,
          onChanged: (on) {
            assign(on);
            onChanged();
          },
        ),
        if (value)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: controller,
              maxLength: RegistrationRules.maxNoteLength,
              decoration: InputDecoration(
                labelText: hint,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FormSectionTitle(
          text: _t('Special needs in the household',
              'Keperluan khas dalam isi rumah'),
          icon: Icons.groups_outlined,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            _needChip(_t('OKU member', 'Ahli OKU'), form.oku,
                (v) => form.oku = v),
            _needChip(_t('Pregnant', 'Hamil'), form.pregnant,
                (v) => form.pregnant = v),
            _needChip(_t('Infant under 2', 'Bayi bawah 2 tahun'), form.infant,
                (v) => form.infant = v),
            _needChip(_t('Elderly 60+', 'Warga emas 60+'), form.elderly,
                (v) => form.elderly = v),
          ],
        ),
        FormSectionTitle(
          text: _t('Health details', 'Maklumat kesihatan'),
          icon: Icons.health_and_safety_outlined,
        ),
        DropdownButtonFormField<String>(
          key: ValueKey('blood-${form.bloodType}-$isMalay'),
          initialValue: form.bloodType,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: _t('Blood type', 'Jenis darah'),
            prefixIcon: const Icon(Icons.bloodtype_outlined),
            border: const OutlineInputBorder(),
          ),
          items: RegistrationRules.bloodTypes.map((value) {
            return DropdownMenuItem<String>(
              value: value,
              child: Text(value == 'Unknown' ? _t('Unknown', 'Tidak tahu') : value),
            );
          }).toList(),
          onChanged: (value) {
            form.bloodType = value ?? 'Unknown';
            onChanged();
          },
        ),
        const SizedBox(height: 4),
        _toggleField(
          title: _t('Any medical conditions?', 'Ada penyakit?'),
          hint: _t('For example asthma, diabetes, heart disease',
              'Contoh asma, kencing manis, penyakit jantung'),
          value: form.hasCondition,
          assign: (v) => form.hasCondition = v,
          controller: form.conditions,
        ),
        _toggleField(
          title: _t('Any drug allergies?', 'Ada alahan ubat?'),
          hint: _t('For example penicillin', 'Contoh penisilin'),
          value: form.hasAllergy,
          assign: (v) => form.hasAllergy = v,
          controller: form.allergies,
        ),
        _toggleField(
          title: _t('Taking regular medication?', 'Ambil ubat tetap?'),
          hint: _t('Name of the medicine', 'Nama ubat'),
          value: form.takesMedication,
          assign: (v) => form.takesMedication = v,
          controller: form.medication,
        ),
        const SizedBox(height: 4),
        TextField(
          controller: form.diet,
          maxLength: RegistrationRules.maxNoteLength,
          decoration: InputDecoration(
            labelText: _t('Special diet (optional)', 'Diet khas (pilihan)'),
            hintText: _t('For example diabetic, no seafood',
                'Contoh diabetik, tiada makanan laut'),
            prefixIcon: const Icon(Icons.restaurant_outlined),
            border: const OutlineInputBorder(),
          ),
        ),
        FormSectionTitle(
          text: _t('Emergency contact', 'Kenalan kecemasan'),
          icon: Icons.contact_phone_outlined,
        ),
        TextField(
          controller: form.emergencyName,
          decoration: InputDecoration(
            labelText: _t('Contact name', 'Nama kenalan'),
            prefixIcon: const Icon(Icons.person_outline),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: form.emergencyPhone,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: _t('Contact phone number', 'Nombor telefon kenalan'),
            hintText: '013-456 7890',
            prefixIcon: const Icon(Icons.phone_outlined),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.lock_outline, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _t('Health details are only visible to the shelter admin.',
                    'Maklumat kesihatan hanya boleh dilihat oleh admin PPS.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
// END OF FILE

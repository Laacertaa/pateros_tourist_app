import 'package:flutter/material.dart';

class AboutUsPage extends StatefulWidget {
  const AboutUsPage({super.key});

  @override
  State<AboutUsPage> createState() => _AboutUsPageState();
}

class _AboutUsPageState extends State<AboutUsPage> {

  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('About Us'),
        backgroundColor: Theme.of(context).primaryColor,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context), // 🔙 back button
        ),
      ),

      // --- BODY CONTENT ---
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                'assets/icon/about_us.jpg',
                fit: BoxFit.cover,
                width: double.infinity,
              ),
            ),
            const SizedBox(height: 24),
            RichText(
              textAlign: TextAlign.center,
              text: const TextSpan(
                style:
                    TextStyle(fontSize: 16, color: Colors.black, height: 1.5),
                children: [
                  TextSpan(text: 'Team '),
                  TextSpan(
                    text: 'RG³B',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(
                      text:
                          ' is a group of dedicated and innovative students composed of:\n\n'),
                  TextSpan(
                    text: 'Jaz Nivrem Ramos\n',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(
                    text: 'Japet Gumapac\n',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(
                    text: 'Albert Garimbao\n',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(
                    text: 'Christian James Gemaguim\n',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(
                    text: 'Reynaldo Baay Jr.\n\n',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(text: 'Our team name, '),
                  TextSpan(
                      text: '“RG³B,”',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(
                      text:
                          ' is derived from the initials of our last names, symbolizing unity and collaboration. As a Capstone Group, we developed '),
                  TextSpan(
                      text: 'Pateros Travel Guide: A Smart Tour App',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(
                      text:
                          ', a mobile application designed to promote and enhance tourism within the '),
                  TextSpan(
                      text: 'Municipality of Pateros',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(
                      text:
                          '. The app serves as an interactive travel companion that guides users to the best destinations, cultural landmarks, and local attractions. Through this project, '),
                  TextSpan(
                      text: 'Team RG³B',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(
                      text:
                          ' aims to make exploring Pateros more accessible, engaging, and informative while showcasing the rich culture and pride of our beloved town.\n\n'),
                  TextSpan(
                    text: 'Special Thanks:\n\n',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(text: 'Hon. Gerald S. German\n'),
                  TextSpan(
                      text: 'Municipality Mayor\n\n',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(
                      text: 'Municipality of Pateros\n\n',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(text: 'Sir Renato Bade\n'),
                  TextSpan(
                      text: 'Head of Pateros Tourist Office\n\n',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(
                      text: 'Pateros Tourist Office\n\n',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(
                      text: 'Pateros Technological College\n\n',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(text: 'Multimedia Network\n'),
                  TextSpan(
                      text: 'SaPateros Team\n\n',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(text: 'Dr. Grace Belgar\n'),
                  TextSpan(
                      text: 'Capstone Adviser\n\n',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  TextSpan(text: 'Aldrin Lizardo\n'),
                  TextSpan(
                      text: 'Quality Assurance\n\n',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import { mount } from "../lib/mount.jsx";
import Layout from "../components/Layout.jsx";
import AboutPage from "../pages/AboutPage.jsx";
import "../styles/index.css";

mount(
  <Layout page="about">
    <AboutPage />
  </Layout>
);
